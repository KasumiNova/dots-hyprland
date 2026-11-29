pragma Singleton

import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property string killDialogQmlPath: FileUtils.trimFileProtocol(Quickshell.shellPath("killDialog.qml"))

    function load() {
        // dummy to force init
    }

    Connections {
        target: Config
        function onReadyChanged() {
            if (Config.ready) checkConflictsProc.running = true
        }
    }

    Process {
        id: checkConflictsProc
        // Only treat kded6 as a tray conflict when it actually owns org.kde.StatusNotifierWatcher
        // (if our persistent quickshell-sni-watcher owns it, kded6 can run peacefully for KDE apps).
        command: ["bash", "-c", `
            owner=$(busctl --user status org.kde.StatusNotifierWatcher | awk -F= '/^PID=/{print $2}')
            kded_conflict=""
            for p in $(pidof kded6); do
                if [ "$p" = "$owner" ]; then
                    kded_conflict="$p"
                    break
                fi
            done
            printf '%s;%s\n' "$kded_conflict" "$(pidof mako dunst)"
        `]
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) {
                console.warn("[ConflictKiller] Conflict probe exited with code:", exitCode);
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = this.text.split(";");
                const conflictingTrays = (parts[0] ?? "").trim().length > 0;
                const conflictingNotifications = (parts[1] ?? "").trim().length > 0;
                var openDialog = false;
                if (conflictingTrays) {
                    if (!Config.options.conflictKiller.autoKillTrays) openDialog = true;
                    else Quickshell.execDetached(["bash", "-c", "killall -w kded6; systemctl --user start quickshell-sni-watcher.service"])
                }
                if (conflictingNotifications) {
                    if (!Config.options.conflictKiller.autoKillNotificationDaemons) openDialog = true;
                    else Quickshell.execDetached(["killall", "mako", "dunst"])
                }
                if (openDialog) {
                    Quickshell.execDetached(["qs", "-p", root.killDialogQmlPath])
                }
            }
        }
    }
}
