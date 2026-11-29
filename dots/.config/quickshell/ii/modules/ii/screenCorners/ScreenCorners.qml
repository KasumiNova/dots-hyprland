import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: screenCorners
    readonly property Toplevel activeWindow: ToplevelManager.activeToplevel
    property var actionForCorner: ({
        [RoundCorner.CornerEnum.TopLeft]: () => GlobalStates.sidebarLeftOpen = !GlobalStates.sidebarLeftOpen,
        [RoundCorner.CornerEnum.BottomLeft]: () => GlobalStates.sidebarLeftOpen = !GlobalStates.sidebarLeftOpen,
        [RoundCorner.CornerEnum.TopRight]: () => GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen,
        [RoundCorner.CornerEnum.BottomRight]: () => GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen
    })

    function triggerCorner(corner) {
        const action = actionForCorner[corner];
        if (action)
            action();
    }

    // One thin horizontal strip per screen edge (top / bottom) halves the Wayland
    // surfaces & Mesa GL contexts compared to 4 separate corner windows while keeping
    // the middle completely click-through via mask regions.
    component CornerPanelWindow: PanelWindow {
        id: cornerPanelWindow
        property bool fullscreen
        required property bool isBottom
        visible: (Config.options.appearance.fakeScreenRounding === 1 || (Config.options.appearance.fakeScreenRounding === 2 && !fullscreen))

        exclusionMode: ExclusionMode.Ignore
        mask: Region {
            Region {
                item: leftCornerSlot.interactionActive ? leftCornerSlot.interactionLoader : null
            }
            Region {
                item: rightCornerSlot.interactionActive ? rightCornerSlot.interactionLoader : null
            }
        }
        WlrLayershell.namespace: "quickshell:screenCorners"
        WlrLayershell.layer: WlrLayer.Overlay
        color: "transparent"

        anchors {
            top: !cornerPanelWindow.isBottom
            bottom: cornerPanelWindow.isBottom
            left: true
            right: true
        }
        margins {
            right: Config.options.interactions.deadPixelWorkaround.enable ? -1 : 0
            bottom: (Config.options.interactions.deadPixelWorkaround.enable && cornerPanelWindow.isBottom) ? -1 : 0
        }

        implicitHeight: Math.max(leftCornerSlot.implicitHeight, rightCornerSlot.implicitHeight)

        CornerSlot {
            id: leftCornerSlot
            anchors {
                left: parent.left
                top: !cornerPanelWindow.isBottom ? parent.top : undefined
                bottom: cornerPanelWindow.isBottom ? parent.bottom : undefined
            }
            corner: cornerPanelWindow.isBottom ? RoundCorner.CornerEnum.BottomLeft : RoundCorner.CornerEnum.TopLeft
            fullscreen: cornerPanelWindow.fullscreen
            onCornerActivated: c => screenCorners.triggerCorner(c)
            bottomVisualMargin: (Config.options.interactions.deadPixelWorkaround.enable && cornerPanelWindow.isBottom) ? 1 : 0
        }

        CornerSlot {
            id: rightCornerSlot
            anchors {
                right: parent.right
                top: !cornerPanelWindow.isBottom ? parent.top : undefined
                bottom: cornerPanelWindow.isBottom ? parent.bottom : undefined
            }
            corner: cornerPanelWindow.isBottom ? RoundCorner.CornerEnum.BottomRight : RoundCorner.CornerEnum.TopRight
            fullscreen: cornerPanelWindow.fullscreen
            onCornerActivated: c => screenCorners.triggerCorner(c)
            rightVisualMargin: Config.options.interactions.deadPixelWorkaround.enable ? 1 : 0
            bottomVisualMargin: (Config.options.interactions.deadPixelWorkaround.enable && cornerPanelWindow.isBottom) ? 1 : 0
        }
    }

    Variants {
        model: Quickshell.screens

        Scope {
            id: monitorScope
            required property var modelData
            property HyprlandMonitor monitor: Hyprland.monitorFor(modelData)

            // Hide when fullscreen
            property list<HyprlandWorkspace> workspacesForMonitor: Hyprland.workspaces.values.filter(workspace => workspace.monitor && workspace.monitor.name == monitor.name)
            property var activeWorkspaceWithFullscreen: workspacesForMonitor.filter(workspace => ((workspace.toplevels.values.filter(window => window.wayland?.fullscreen)[0] != undefined) && workspace.active))[0]
            property bool fullscreen: activeWorkspaceWithFullscreen != undefined

            CornerPanelWindow {
                screen: modelData
                isBottom: false
                fullscreen: monitorScope.fullscreen
            }
            CornerPanelWindow {
                screen: modelData
                isBottom: true
                fullscreen: monitorScope.fullscreen
            }
        }
    }
}
