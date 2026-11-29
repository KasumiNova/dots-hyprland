pragma ComponentBehavior: Bound
import qs
import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

Scope {
    id: root

    property int readyScreenCount: 0
    property bool allScreensReady: false

    function dismiss() {
        GlobalStates.regionSelectorOpen = false;
        root.readyScreenCount = 0;
        root.allScreensReady = false;
    }

    function beginOpen() {
        root.readyScreenCount = 0;
        root.allScreensReady = false;
        GlobalStates.regionSelectorOpen = true;
    }

    function markScreenReady() {
        if (!GlobalStates.regionSelectorOpen || root.allScreensReady)
            return;
        root.readyScreenCount += 1;
        if (root.readyScreenCount >= Math.max(1, Quickshell.screens.length)) {
            root.allScreensReady = true;
        }
    }

    Timer {
        id: syncReadyFallbackTimer
        interval: 600
        repeat: false
        running: GlobalStates.regionSelectorOpen && !root.allScreensReady
        onTriggered: {
            if (GlobalStates.regionSelectorOpen && !root.allScreensReady) {
                console.warn("[Region Selector] Timed out waiting for all screens to finish capture; revealing ready overlays.");
                root.allScreensReady = true;
            }
        }
    }

    property var action: RegionSelection.SnipAction.Copy
    property var selectionMode: RegionSelection.SelectionMode.RectCorners

    // Optional resident ONNX vision daemon (OmniParser v2 + RapidOCR), off by default
    Process {
        id: visionDaemonProc
        running: Config.options.regionSelector.vision.keepResident
        command: ["bash", `${Directories.scriptPath}/images/vision-daemon-venv.sh`]
        onExited: (exitCode, exitStatus) => {
            if (Config.options.regionSelector.vision.keepResident && exitCode !== 0) {
                console.warn(`[Region Selector] Vision daemon exited unexpectedly with code ${exitCode}`);
            }
        }
    }

    Variants {
        model: Quickshell.screens
        delegate: Loader {
            id: regionSelectorLoader
            required property var modelData
            active: GlobalStates.regionSelectorOpen

            sourceComponent: RegionSelection {
                id: regionSelection
                screen: regionSelectorLoader.modelData
                syncReady: root.allScreensReady
                onScreenPrepared: root.markScreenReady()
                onDismiss: root.dismiss()
                action: root.action
                selectionMode: root.selectionMode
                onActionChanged: {
                    if (root.action !== action)
                        root.action = action;
                }
                onSelectionModeChanged: {
                    if (root.selectionMode !== selectionMode)
                        root.selectionMode = selectionMode;
                }
                Connections {
                    target: root
                    function onActionChanged() {
                        if (regionSelection.action !== root.action)
                            regionSelection.action = root.action;
                    }
                    function onSelectionModeChanged() {
                        if (regionSelection.selectionMode !== root.selectionMode)
                            regionSelection.selectionMode = root.selectionMode;
                    }
                }
            }
        }
    }

    function screenshot() {
        root.action = RegionSelection.SnipAction.Copy;
        root.selectionMode = RegionSelection.SelectionMode.RectCorners;
        root.beginOpen();
    }

    function search() {
        root.action = RegionSelection.SnipAction.Search;
        if (Config.options.search.imageSearch.useCircleSelection) {
            root.selectionMode = RegionSelection.SelectionMode.Circle;
        } else {
            root.selectionMode = RegionSelection.SelectionMode.RectCorners;
        }
        root.beginOpen();
    }

    function ocr() {
        root.action = RegionSelection.SnipAction.CharRecognition;
        root.selectionMode = RegionSelection.SelectionMode.RectCorners;
        root.beginOpen();
    }

    function record() {
        root.action = RegionSelection.SnipAction.Record;
        root.selectionMode = RegionSelection.SelectionMode.RectCorners;
        // If already open then re-trigger to stop recording
        if (GlobalStates.regionSelectorOpen)
            GlobalStates.regionSelectorOpen = false;
        root.beginOpen();
    }

    function recordWithSound() {
        root.action = RegionSelection.SnipAction.RecordWithSound;
        root.selectionMode = RegionSelection.SelectionMode.RectCorners;
        // If already open then re-trigger to stop recording
        if (GlobalStates.regionSelectorOpen)
            GlobalStates.regionSelectorOpen = false;
        root.beginOpen();
    }

    IpcHandler {
        target: "region"

        function screenshot() {
            root.screenshot();
        }
        function search() {
            root.search();
        }
        function ocr() {
            root.ocr();
        }
        function record() {
            root.record();
        }
        function recordWithSound() {
            root.recordWithSound();
        }
    }

    GlobalShortcut {
        name: "regionScreenshot"
        description: "Takes a screenshot of the selected region"
        onPressed: root.screenshot()
    }
    GlobalShortcut {
        name: "regionSearch"
        description: "Searches the selected region"
        onPressed: root.search()
    }
    GlobalShortcut {
        name: "regionOcr"
        description: "Recognizes text in the selected region"
        onPressed: root.ocr()
    }
    GlobalShortcut {
        name: "regionRecord"
        description: "Records the selected region"
        onPressed: root.record()
    }
    GlobalShortcut {
        name: "regionRecordWithSound"
        description: "Records the selected region with sound"
        onPressed: root.recordWithSound()
    }
}
