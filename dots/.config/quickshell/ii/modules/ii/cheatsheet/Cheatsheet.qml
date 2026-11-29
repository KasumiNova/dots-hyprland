import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt.labs.synchronizer
import Quickshell.Io
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Scope { // Scope
    id: root
    property bool cheatsheetOpen: false
    property var tabButtonList: [
        {
            "icon": "keyboard",
            "name": Translation.tr("Keybinds")
        },
        {
            "icon": "experiment",
            "name": Translation.tr("Elements")
        },
    ]

    PanelWindow { // Window (kept warm like Overview for instant toggle)
        id: cheatsheetRoot
        visible: root.cheatsheetOpen

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        function hide() {
            root.cheatsheetOpen = false;
        }
        exclusiveZone: 0
        implicitWidth: cheatsheetBackground.width + Appearance.sizes.elevationMargin * 2
        implicitHeight: cheatsheetBackground.height + Appearance.sizes.elevationMargin * 2
        WlrLayershell.namespace: "quickshell:cheatsheet"
        WlrLayershell.keyboardFocus: root.cheatsheetOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        color: "transparent"

        mask: Region {
            item: root.cheatsheetOpen ? cheatsheetBackground : null
        }

        onVisibleChanged: {
            if (visible) {
                GlobalFocusGrab.addDismissable(cheatsheetRoot);
                Qt.callLater(() => {
                    if (!root.cheatsheetOpen)
                        return;
                    if (swipeView.currentIndex === 0) {
                        keybindsPage.focusSearch();
                    } else {
                        cheatsheetBackground.forceActiveFocus();
                    }
                });
            } else {
                GlobalFocusGrab.removeDismissable(cheatsheetRoot);
                keybindsPage.resetSearch();
            }
        }
        Component.onDestruction: {
            GlobalFocusGrab.removeDismissable(cheatsheetRoot);
        }
        Connections {
            target: GlobalFocusGrab
            function onDismissed() {
                cheatsheetRoot.hide();
            }
        }

        // Background
        StyledRectangularShadow {
            target: cheatsheetBackground
            visible: root.cheatsheetOpen
        }
        Rectangle {
            id: cheatsheetBackground
            visible: root.cheatsheetOpen
            anchors.centerIn: parent
            color: Appearance.colors.colLayer0
            border.width: 1
            border.color: Appearance.colors.colLayer0Border
            radius: Appearance.rounding.large
            property real padding: 20
            implicitWidth: cheatsheetColumnLayout.implicitWidth + padding * 2
            implicitHeight: cheatsheetColumnLayout.implicitHeight + padding * 2

            function cycleTab(delta) {
                const len = root.tabButtonList.length;
                tabBar.setCurrentIndex((tabBar.currentIndex + delta + len) % len);
            }

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    if (swipeView.currentIndex === 0 && keybindsPage.isSearching) {
                        keybindsPage.clearSearch();
                    } else {
                        cheatsheetRoot.hide();
                    }
                    event.accepted = true;
                } else if (event.key === Qt.Key_Slash && event.modifiers === Qt.NoModifier) {
                    tabBar.setCurrentIndex(0);
                    keybindsPage.focusSearch(false);
                    event.accepted = true;
                } else if (event.modifiers === Qt.ControlModifier) {
                    if (event.key === Qt.Key_F) {
                        tabBar.setCurrentIndex(0);
                        keybindsPage.focusSearch(true);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_PageDown || event.key === Qt.Key_Tab) {
                        cheatsheetBackground.cycleTab(1);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_PageUp || event.key === Qt.Key_Backtab) {
                        cheatsheetBackground.cycleTab(-1);
                        event.accepted = true;
                    }
                }
            }

            RippleButton { // Close button
                id: closeButton
                z: 2
                implicitWidth: 40
                implicitHeight: 40
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colLayer1
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colRipple: Appearance.colors.colLayer2Active
                anchors {
                    top: parent.top
                    right: parent.right
                    topMargin: 20
                    rightMargin: 20
                }

                onClicked: {
                    cheatsheetRoot.hide();
                }

                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    horizontalAlignment: Text.AlignHCenter
                    font.pixelSize: Appearance.font.pixelSize.title
                    color: Appearance.colors.colOnSurfaceVariant
                    text: "close"
                }
            }

            ColumnLayout { // Real content
                id: cheatsheetColumnLayout
                anchors.centerIn: parent
                spacing: 12

                Toolbar {
                    Layout.alignment: Qt.AlignHCenter
                    enableShadow: false
                    ToolbarTabBar {
                        id: tabBar
                        tabButtonList: root.tabButtonList

                        Synchronizer on currentIndex {
                            property alias source: swipeView.currentIndex
                        }
                    }
                }

                SwipeView { // Content pages
                    id: swipeView
                    Layout.topMargin: 2
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10
                    currentIndex: Persistent.states.cheatsheet.tabIndex
                    onCurrentIndexChanged: {
                        Persistent.states.cheatsheet.tabIndex = currentIndex;
                        if (!root.cheatsheetOpen)
                            return;
                        if (currentIndex === 0) {
                            Qt.callLater(() => keybindsPage.focusSearch());
                        } else {
                            cheatsheetBackground.forceActiveFocus();
                        }
                    }

                    implicitWidth: Math.max(keybindsPage.implicitWidth, periodicTablePage.implicitWidth)
                    implicitHeight: Math.max(keybindsPage.implicitHeight, periodicTablePage.implicitHeight)

                    clip: true

                    CheatsheetKeybinds {
                        id: keybindsPage
                        onCloseRequested: cheatsheetRoot.hide()
                        onTabCycleRequested: delta => cheatsheetBackground.cycleTab(delta)
                    }

                    Item {
                        id: periodicTablePage
                        implicitWidth: periodicTableLoader.item ? periodicTableLoader.item.implicitWidth : keybindsPage.implicitWidth
                        implicitHeight: periodicTableLoader.item ? periodicTableLoader.item.implicitHeight : keybindsPage.implicitHeight

                        Loader {
                            id: periodicTableLoader
                            anchors.fill: parent
                            property bool loadedOnce: false
                            active: loadedOnce || (root.cheatsheetOpen && swipeView.currentIndex === 1)
                            asynchronous: true
                            onStatusChanged: {
                                if (status === Loader.Ready)
                                    loadedOnce = true;
                            }
                            sourceComponent: CheatsheetPeriodicTable {}
                        }
                    }
                }
            }
        }
    }

    IpcHandler {
        target: "cheatsheet"

        function toggle(): void {
            root.cheatsheetOpen = !root.cheatsheetOpen;
        }

        function close(): void {
            root.cheatsheetOpen = false;
        }

        function open(): void {
            root.cheatsheetOpen = true;
        }
    }

    GlobalShortcut {
        name: "cheatsheetToggle"
        description: "Toggles cheatsheet on press"

        onPressed: {
            root.cheatsheetOpen = !root.cheatsheetOpen;
        }
    }

    GlobalShortcut {
        name: "cheatsheetOpen"
        description: "Opens cheatsheet on press"

        onPressed: {
            root.cheatsheetOpen = true;
        }
    }

    GlobalShortcut {
        name: "cheatsheetClose"
        description: "Closes cheatsheet on press"

        onPressed: {
            root.cheatsheetOpen = false;
        }
    }
}
