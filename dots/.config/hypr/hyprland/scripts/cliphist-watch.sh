#!/usr/bin/env bash
# Supervise `wl-paste --watch` for cliphist with per-event store timeouts,
# non-blocking Quickshell IPC notification, and automatic restart on disconnect.
#
# Why this wrapper exists:
# wl-clipboard <= 2.3.0 does not check the return value of wl_display_flush()
# before waitpid() in watch mode. If the Wayland socket disconnects or backs up,
# libwayland keeps the dup'd pipe write-end fd open in its outgoing queue while
# `cliphist store` blocks forever reading EOF, deadlocking that MIME watcher.
# Wrapping `cliphist store` with `timeout --kill-after` breaks the pipe deadlock
# so `wl-paste` exits cleanly on the next dispatch and this supervisor restarts it.

set -euo pipefail

SELF_PATH="$(readlink -f -- "${BASH_SOURCE[0]}")"
if [[ -z "$SELF_PATH" ]]; then
    printf '[cliphist-watch] [err] Failed to resolve script path\n' >&2
    exit 1
fi
readonly SELF_PATH
readonly IPC_TIMEOUT="${CLIPHIST_IPC_TIMEOUT:-3s}"

CHILD_PID=""
STOPPING=0

log_msg() {
    local level="$1"
    shift
    local msg="$*"
    printf '[cliphist-watch] [%s] %s\n' "$level" "$msg" >&2
    if command -v logger >/dev/null 2>&1; then
        logger -t cliphist-watch -p "user.${level}" -- "$msg" 2>/dev/null || true
    fi
}

require_cmd() {
    local cmd="$1"
    if ! command -v "$cmd" >/dev/null 2>&1; then
        log_msg err "Required command not found: ${cmd}"
        exit 1
    fi
}

validate_watch_type() {
    local watch_type="$1"
    case "$watch_type" in
        text|image) ;;
        *)
            log_msg err "Unsupported watch type '${watch_type}' (expected 'text' or 'image')"
            exit 2
            ;;
    esac
}

validate_duration() {
    local duration="$1"
    if [[ ! "$duration" =~ ^[0-9]+(\.[0-9]+)?[smhd]?$ ]] || [[ "$duration" =~ ^0+(\.0+)?[smhd]?$ ]]; then
        log_msg err "Invalid timeout duration: '${duration}'"
        exit 2
    fi
}

default_timeout_for() {
    local watch_type="$1"
    if [[ -n "${CLIPHIST_STORE_TIMEOUT:-}" ]]; then
        printf '%s' "$CLIPHIST_STORE_TIMEOUT"
        return 0
    fi
    case "$watch_type" in
        text)  printf '5s' ;;
        image) printf '15s' ;;
    esac
}

resolve_runtime_dir() {
    printf '%s' "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
}

wayland_socket_alive() {
    local runtime_dir
    runtime_dir="$(resolve_runtime_dir)"
    local display="${WAYLAND_DISPLAY:-}"
    [[ -n "$display" ]] || return 1
    if [[ "$display" == /* ]]; then
        [[ -S "$display" ]]
    else
        [[ -S "${runtime_dir}/${display}" ]]
    fi
}

run_store_callback() {
    local watch_type="$1"
    local store_timeout="$2"

    validate_watch_type "$watch_type"
    validate_duration "$store_timeout"
    validate_duration "$IPC_TIMEOUT"

    local rc=0
    set +e
    timeout --kill-after=2s "$store_timeout" cliphist store
    rc=$?
    set -e

    if (( rc == 124 || rc == 137 )); then
        log_msg warning "cliphist store (${watch_type}) timed out after ${store_timeout} (exit ${rc}); released wl-paste to break potential pipe deadlock"
        exit "$rc"
    elif (( rc != 0 )); then
        log_msg err "cliphist store (${watch_type}) failed with exit code ${rc}"
        exit "$rc"
    fi

    # Skip IPC notification when wl-paste explicitly marks clipboard as empty or sensitive.
    if [[ "${CLIPBOARD_STATE:-data}" != "data" ]]; then
        exit 0
    fi

    if command -v qs >/dev/null 2>&1; then
        # Run IPC update asynchronously with closed stdin so it never blocks wl-paste's
        # Wayland event loop or holds the clipboard pipe open, while keeping stderr open
        # so log_msg output is preserved.
        (
            qs_cfg="${qsConfig:-ii}"
            ipc_rc=0
            out="$(timeout --kill-after=1s "$IPC_TIMEOUT" qs -c "$qs_cfg" ipc call cliphistService update 2>&1 </dev/null)" || ipc_rc=$?
            if (( ipc_rc != 0 )); then
                log_msg warning "qs ipc cliphistService update (${watch_type}) failed (exit ${ipc_rc}): ${out:-no output}"
            fi
        ) </dev/null >/dev/null &
    fi

    exit 0
}

cleanup_supervisor() {
    STOPPING=1
    if [[ -n "$CHILD_PID" ]] && kill -0 "$CHILD_PID" 2>/dev/null; then
        kill -TERM "$CHILD_PID" 2>/dev/null || true
        wait "$CHILD_PID" 2>/dev/null || true
    fi
}

run_supervisor() {
    local watch_type="$1"
    local store_timeout="${2:-$(default_timeout_for "$watch_type")}"

    validate_watch_type "$watch_type"
    validate_duration "$store_timeout"
    validate_duration "$IPC_TIMEOUT"

    require_cmd wl-paste
    require_cmd cliphist
    require_cmd timeout
    require_cmd flock

    local runtime_dir
    runtime_dir="$(resolve_runtime_dir)"

    if ! wayland_socket_alive; then
        log_msg err "Wayland display socket not found (WAYLAND_DISPLAY='${WAYLAND_DISPLAY:-}', runtime_dir='${runtime_dir}')"
        exit 1
    fi

    if [[ ! -d "$runtime_dir" || ! -w "$runtime_dir" ]]; then
        log_msg err "Runtime directory unavailable for lock file: '${runtime_dir}'"
        exit 1
    fi

    local raw_tag="${HYPRLAND_INSTANCE_SIGNATURE:-${WAYLAND_DISPLAY:-default}}"
    local session_tag="${raw_tag//[^a-zA-Z0-9._-]/_}"
    local lock_file="${runtime_dir}/cliphist-watch-${session_tag}-${watch_type}.lock"

    exec 9>>"$lock_file"
    if ! flock -n 9; then
        log_msg info "Watcher for ${watch_type} already running (${lock_file}); exiting duplicate instance"
        exit 0
    fi

    CHILD_PID=""
    STOPPING=0
    trap 'cleanup_supervisor; exit 0' INT TERM HUP

    local backoff=1
    local max_backoff=10
    local stable_seconds=30

    log_msg info "Starting cliphist watcher for ${watch_type} (store_timeout=${store_timeout}, ipc_timeout=${IPC_TIMEOUT})"

    while (( STOPPING == 0 )); do
        if ! wayland_socket_alive; then
            log_msg info "Wayland socket no longer present; stopping cliphist watcher (${watch_type})"
            break
        fi

        local start_ts="$SECONDS"
        local rc=0

        # Close fd 9 for the child so the lock fd is never inherited by wl-paste or callbacks.
        wl-paste --type "$watch_type" --watch bash "$SELF_PATH" --store "$watch_type" "$store_timeout" 9>&- &
        CHILD_PID=$!

        set +e
        wait "$CHILD_PID"
        rc=$?
        set -e
        CHILD_PID=""

        if (( STOPPING != 0 )); then
            break
        fi

        local elapsed=$(( SECONDS - start_ts ))
        if (( elapsed >= stable_seconds )); then
            backoff=1
        fi

        if ! wayland_socket_alive; then
            log_msg info "Wayland socket gone after wl-paste (${watch_type}) exited (${rc}); stopping watcher"
            break
        fi

        log_msg warning "wl-paste (${watch_type}) exited with code ${rc} after ${elapsed}s; restarting in ${backoff}s"

        sleep "$backoff" 9>&- &
        CHILD_PID=$!
        wait "$CHILD_PID" 2>/dev/null || true
        CHILD_PID=""

        backoff=$(( backoff * 2 ))
        if (( backoff > max_backoff )); then
            backoff="$max_backoff"
        fi
    done

    trap - INT TERM HUP
}

main() {
    if (( $# < 1 )); then
        log_msg err "Usage: $0 <text|image> [store_timeout] | $0 --store <text|image> <store_timeout>"
        exit 2
    fi

    case "$1" in
        --store)
            if (( $# != 3 )); then
                log_msg err "Usage: $0 --store <text|image> <store_timeout>"
                exit 2
            fi
            run_store_callback "$2" "$3"
            ;;
        -h|--help)
            printf 'Usage:\n  %s <text|image> [store_timeout]\n  %s --store <text|image> <store_timeout>\n' "$0" "$0"
            exit 0
            ;;
        *)
            if (( $# > 2 )); then
                log_msg err "Too many arguments. Usage: $0 <text|image> [store_timeout]"
                exit 2
            fi
            run_supervisor "$1" "${2:-}"
            ;;
    esac
}

main "$@"
