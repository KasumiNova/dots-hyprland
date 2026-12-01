pragma Singleton
pragma ComponentBehavior: Bound

import qs
import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Double-copy (Ctrl+C then Ctrl+C) helper:
 * - Implemented by watching Wayland clipboard change events via `wl-paste --watch`.
 *   (Pressing Ctrl+C twice often does NOT change clipboard text, so
 *   Quickshell.clipboardTextChanged may not fire for the 2nd copy.)
 * - When two identical clipboard updates happen within `intervalMs`, it opens the left sidebar,
 *   switches to the Translator tab, and injects the clipboard text.
 * - Disabled automatically while "game mode" is active (Hyprland animations:enabled == 0).
 */
Singleton {
    id: root

    property bool enabled: (Config.ready && (Config.options?.sidebar?.translator?.doubleCopyTranslateClipboard ?? false))
    property int intervalMs: (Config.options?.sidebar?.translator?.doubleCopyIntervalMs ?? 450)

    // Avoid false positives when a clipboard manager rewrites the same content immediately
    // after a single copy. Human double-taps are usually >100ms.
    readonly property int _minDoubleCopyGapMs: 120

    property string _lastText: ""
    property double _lastTs: 0

    property string _pendingText: ""
    property bool _probeInFlight: false
    property bool gameModeActive: false

    function load() { } // Dummy to force init

    function _onCopyEvent() {
        if (!root.enabled) return;
        readClipboardProc.running = false;
        readClipboardProc.running = true;
    }

    function _handleCopyEvent(text) {
        if (!root.enabled) return;

        const t = (text ?? "").trim();
        if (t.length === 0) return;

        const now = Date.now();
        const within = (now - root._lastTs) <= root.intervalMs;
        const gapOk = (now - root._lastTs) >= root._minDoubleCopyGapMs;
        const same = t === root._lastText;

        root._lastTs = now;
        root._lastText = t;

        if (!within || !gapOk || !same) return;

        root._pendingText = t;
        root._runGameModeProbe();

        // Cooldown: require a fresh pair of copy-events for the next trigger.
        root._lastTs = 0;
        root._lastText = "";
    }

    function _runGameModeProbe() {
        if (root._probeInFlight) return;
        root._probeInFlight = true;
        gameModeProbe.running = false;
        gameModeProbe.running = true;
    }

    // Long-running watcher that triggers once per Wayland text clipboard change.
    Process {
        id: clipboardWatchProc
        // Use `exec` so wl-paste replaces bash (preventing orphan watchers on reload),
        // limit to text so large image copies are never drained here, and guard `cat`
        // with a timeout so wl-paste pipe deadlocks can trigger onExited + restart.
        command: ["bash", "-c", "exec wl-paste --type text --watch bash -c 'if timeout --kill-after=1s 3s cat >/dev/null; then echo __QS_COPY_EVENT__; else rc=$?; echo \"[ClipboardTranslateTrigger] clipboard pipe read failed/timed out (exit ${rc})\" >&2; exit \"$rc\"; fi'"]
        running: root.enabled
        stdout: SplitParser {
            onRead: (line) => {
                if ((line ?? "").trim() === "__QS_COPY_EVENT__") root._onCopyEvent();
            }
        }
        stderr: SplitParser {
            onRead: (line) => {
                const msg = (line ?? "").trim();
                if (msg.length > 0) console.warn(msg);
            }
        }
        onExited: (exitCode, exitStatus) => {
            // If wl-paste isn't available or the watcher dies, retry slowly.
            if (root.enabled) {
                console.error("[ClipboardTranslateTrigger] wl-paste watcher exited:", exitCode, exitStatus);
                watchRestartTimer.restart();
            }
        }
    }

    Timer {
        id: watchRestartTimer
        interval: 2000
        repeat: false
        onTriggered: {
            if (root.enabled && !clipboardWatchProc.running) clipboardWatchProc.running = true;
        }
    }

    // Fetch clipboard text on each copy event (works even if content is unchanged).
    Process {
        id: readClipboardProc
        property string capturedText: ""
        property bool streamFinished: false
        property bool exited: false
        property int lastExitCode: 0

        function _maybeDispatch() {
            if (!streamFinished || !exited) return;
            const text = capturedText;
            const rc = lastExitCode;
            capturedText = "";
            streamFinished = false;
            exited = false;
            lastExitCode = 0;
            if (rc === 0) {
                root._handleCopyEvent(text);
            } else {
                console.warn("[ClipboardTranslateTrigger] readClipboardProc failed with exit code:", rc);
            }
        }

        // Only fall back to `text/plain` when utf-8 MIME is unavailable (exit 1);
        // never retry after a timeout (124/137) so deadlocked clipboard owners fail fast.
        command: [
            "bash", "-c",
            "rc=0; err=$(mktemp) || exit 1; trap 'rm -f \"$err\"' EXIT; trap 'exit 130' INT; trap 'exit 143' TERM; " +
            "timeout --kill-after=1s 3s wl-paste --type 'text/plain;charset=utf-8' 2>\"$err\" || rc=$?; " +
            "if [ \"$rc\" -eq 0 ]; then exit 0; fi; " +
            "if [ \"$rc\" -eq 1 ]; then " +
            "  rc=0; timeout --kill-after=1s 3s wl-paste --type text/plain 2>\"$err\" || rc=$?; " +
            "  if [ \"$rc\" -eq 0 ]; then exit 0; fi; " +
            "fi; " +
            "msg=$(tr '\\n' ' ' <\"$err\"); " +
            "echo \"[ClipboardTranslateTrigger] wl-paste read failed (exit ${rc}): ${msg:-no output}\" >&2; " +
            "exit \"$rc\""
        ]
        onRunningChanged: {
            if (running) {
                capturedText = "";
                streamFinished = false;
                exited = false;
                lastExitCode = 0;
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                readClipboardProc.capturedText = text;
                readClipboardProc.streamFinished = true;
                readClipboardProc._maybeDispatch();
            }
        }
        stderr: SplitParser {
            onRead: (line) => {
                const msg = (line ?? "").trim();
                if (msg.length > 0) console.warn(msg);
            }
        }
        onExited: (exitCode, exitStatus) => {
            readClipboardProc.lastExitCode = exitCode;
            readClipboardProc.exited = true;
            readClipboardProc._maybeDispatch();
        }
    }

    Process {
        id: gameModeProbe
        // Same detection as GameModeToggle.qml:
        // - exitCode == 0 => animations:enabled != 0 => NOT game mode
        // - exitCode != 0 => animations:enabled == 0 => game mode
        command: ["bash", "-c", `test "$(hyprctl getoption animations:enabled -j | jq ".int")" -ne 0`]

        onExited: (exitCode, exitStatus) => {
            root._probeInFlight = false;
            root.gameModeActive = exitCode !== 0;

            const text = (root._pendingText ?? "").trim();
            root._pendingText = "";

            if (text.length === 0) return;
            if (!root.enabled) return;
            if (root.gameModeActive) return;
            if (!(Config.options?.sidebar?.translator?.enable ?? false)) return;
            if ((Config.options?.panelFamily ?? "ii") !== "ii") return;

            // Set text first, then open sidebar with tab request
            GlobalStates.sidebarLeftTranslatorRequestedText = text;
            GlobalStates.sidebarLeftRequestedTab = "translator";
            GlobalStates.sidebarLeftOpen = true;
        }
    }
}
