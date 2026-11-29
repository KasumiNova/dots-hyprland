pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    // property string cliphistBinary: FileUtils.trimFileProtocol(`${Directories.home}/.cargo/bin/stash`)
    property string cliphistBinary: "cliphist"
    property real pasteDelay: 0.05
    property string pressPasteCommand: "ydotool key -d 1 29:1 47:1 47:0 29:0"
    property bool sloppySearch: Config.options?.search.sloppy ?? false
    property real scoreThreshold: 0.2
    property list<string> entries: []

    // cliphist stores history in a sqlite DB under XDG_CACHE_HOME (usually ~/.cache/cliphist/db)
    readonly property string cliphistDbPath: FileUtils.trimFileProtocol(`${Directories.cache}/cliphist/db`)
    readonly property var preparedEntries: entries.map(a => ({
        name: Fuzzy.prepare(`${a.replace(/^\s*\S+\s+/, "")}`),
        entry: a
    }))
    function fuzzyQuery(search: string): var {
        if (search.trim() === "") {
            return entries;
        }
        if (root.sloppySearch) {
            const results = entries.slice(0, 100).map(str => ({
                entry: str,
                score: Levendist.computeTextMatchScore(str.toLowerCase(), search.toLowerCase())
            })).filter(item => item.score > root.scoreThreshold)
                .sort((a, b) => b.score - a.score)
            return results
                .map(item => item.entry)
        }

        return Fuzzy.go(search, preparedEntries, {
            all: true,
            key: "name"
        }).map(r => {
            return r.obj.entry
        });
    }

    property bool _pendingRefresh: false
    readonly property int maxDecodedCacheFiles: 80

    function entryIsImage(entry) {
        return !!(/^\d+\t\[\[.*binary data.*\d+x\d+.*\]\]$/.test(entry))
    }

    function _entryNumber(entry) {
        const match = (entry ?? "").match(/^(\d+)\t/);
        return match ? match[1] : "";
    }

    function _entriesEqual(a, b) {
        if (a.length !== b.length)
            return false;
        for (let i = 0; i < a.length; ++i) {
            if (a[i] !== b[i])
                return false;
        }
        return true;
    }

    function _pruneDecodedCache() {
        const cacheDir = StringUtils.shellSingleQuoteEscape(Directories.cliphistDecode);
        const keep = root.maxDecodedCacheFiles;
        Quickshell.execDetached([
            "bash", "-c",
            `[ -d '${cacheDir}' ] || exit 0; ls -1t '${cacheDir}' 2>/dev/null | awk 'NR>${keep}' | while IFS= read -r f; do rm -f '${cacheDir}'/"$f"; done`
        ]);
    }

    function refresh() {
        if (readProc.running) {
            root._pendingRefresh = true;
            return;
        }
        readProc.buffer = []
        readProc.running = true
    }

    function copy(entry) {
        if (root.cliphistBinary.includes("cliphist")) // Classic cliphist
            // IMPORTANT: use printf '%s' to avoid treating '%' in clipboard content as format specifiers.
            Quickshell.execDetached(["bash", "-c", `printf '%s' '${StringUtils.shellSingleQuoteEscape(entry)}' | ${root.cliphistBinary} decode | wl-copy`]);
        else { // Stash
            const entryNumber = entry.split("\t")[0];
            Quickshell.execDetached(["bash", "-c", `${root.cliphistBinary} decode ${entryNumber} | wl-copy`]);
        }
    }

    function paste(entry) {
        if (root.cliphistBinary.includes("cliphist")) // Classic cliphist
            Quickshell.execDetached(["bash", "-c", `printf '%s' '${StringUtils.shellSingleQuoteEscape(entry)}' | ${root.cliphistBinary} decode | wl-copy && wl-paste`]);
        else { // Stash
            const entryNumber = entry.split("\t")[0];
            Quickshell.execDetached(["bash", "-c", `${root.cliphistBinary} decode ${entryNumber} | wl-copy; ${root.pressPasteCommand}`]);
        }
    }

    function superpaste(count, isImage = false) {
        // Find entries
        const targetEntries = entries.filter(entry => {
            if (!isImage) return true;
            return entryIsImage(entry);
        }).slice(0, count)
        const pasteCommands = [...targetEntries].reverse().map(entry => `printf '%s' '${StringUtils.shellSingleQuoteEscape(entry)}' | ${root.cliphistBinary} decode | wl-copy && sleep ${root.pasteDelay} && ${root.pressPasteCommand}`)
        // Act
        Quickshell.execDetached(["bash", "-c", pasteCommands.join(` && sleep ${root.pasteDelay} && `)]);
    }

    Process {
        id: deleteProc
        property string deletingEntryNumber: ""
        function deleteEntry(entry) {
            deletingEntryNumber = root._entryNumber(entry);
            const escapedEntry = StringUtils.shellSingleQuoteEscape(entry);
            const cacheDir = StringUtils.shellSingleQuoteEscape(Directories.cliphistDecode);
            const removeCache = deletingEntryNumber !== ""
                ? `; rm -f '${cacheDir}/${deletingEntryNumber}'`
                : "";
            deleteProc.command = [
                "bash", "-c",
                `printf '%s' '${escapedEntry}' | ${root.cliphistBinary} delete${removeCache}`
            ];
            deleteProc.running = true;
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) {
                console.error("[Cliphist] Failed to delete entry with code", exitCode, "and status", exitStatus);
            }
            root.refresh();
        }
    }

    function deleteEntry(entry) {
        deleteProc.deleteEntry(entry);
    }

    Process {
        id: wipeProc
        // Also clear wl-clipboard and remove cliphist db files to reset entry sequence numbers.
        command: ["bash", "-c", (() => {
            const cacheDir = StringUtils.shellSingleQuoteEscape(Directories.cliphistDecode);
            const cleanCache = `find '${cacheDir}' -mindepth 1 -maxdepth 1 -type f -delete 2>/dev/null || true`;
            if (root.cliphistBinary.includes("cliphist")) {
                const db = StringUtils.shellSingleQuoteEscape(root.cliphistDbPath);
                return `${root.cliphistBinary} wipe; `
                    + `(wl-copy --clear 2>/dev/null || wl-copy </dev/null || true); `
                    + `rm -f '${db}' '${db}-shm' '${db}-wal' || true; `
                    + cleanCache;
            }
            // Fallback for stash/other implementations
            return `${root.cliphistBinary} wipe; (wl-copy --clear 2>/dev/null || wl-copy </dev/null || true); ${cleanCache}`;
        })()]
        onExited: (exitCode, exitStatus) => {
            root.refresh();
        }
    }

    function wipe() {
        // Clear UI immediately while the wipe is running.
        root.entries = [];
        wipeProc.running = true;
    }

    Connections {
        target: Quickshell
        function onClipboardTextChanged() {
            delayedUpdateTimer.restart()
        }
    }

    Timer {
        id: delayedUpdateTimer
        interval: Config.options.hacks.arbitraryRaceConditionDelay
        repeat: false
        onTriggered: {
            root.refresh()
        }
    }

    Process {
        id: readProc
        property list<string> buffer: []

        command: [root.cliphistBinary, "list"]

        stdout: SplitParser {
            onRead: (line) => {
                readProc.buffer.push(line)
            }
        }

        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) {
                if (!root._entriesEqual(root.entries, readProc.buffer)) {
                    root.entries = readProc.buffer
                    root._pruneDecodedCache()
                }
            } else {
                console.error("[Cliphist] Failed to refresh with code", exitCode, "and status", exitStatus)
            }
            if (root._pendingRefresh) {
                root._pendingRefresh = false;
                root.refresh();
            }
        }
    }

    IpcHandler {
        target: "cliphistService"

        function update(): void {
            root.refresh()
        }
    }
}
