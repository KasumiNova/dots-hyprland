pragma ComponentBehavior: Bound
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

// Options toolbar
Toolbar {
    id: root

    // Use a synchronizer on these
    property var action
    property var selectionMode
    // Signals
    signal dismiss()

    readonly property bool supportsActionSwitch:
        root.action === RegionSelection.SnipAction.Copy
        || root.action === RegionSelection.SnipAction.Edit
        || root.action === RegionSelection.SnipAction.CharRecognition

    ToolbarTabBar {
        id: actionTabBar
        visible: root.supportsActionSwitch
        tabButtonList: [
            {"icon": "content_cut", "name": Translation.tr("Screenshot")},
            {"icon": "document_scanner", "name": Translation.tr("OCR")}
        ]

        function syncFromAction() {
            const targetIdx = root.action === RegionSelection.SnipAction.CharRecognition ? 1 : 0;
            if (currentIndex !== targetIdx)
                setCurrentIndex(targetIdx);
        }

        Component.onCompleted: syncFromAction()
        Connections {
            target: root
            function onActionChanged() {
                actionTabBar.syncFromAction();
            }
        }
        onCurrentIndexChanged: {
            if (!root.supportsActionSwitch)
                return;
            const desired = currentIndex === 1
                ? RegionSelection.SnipAction.CharRecognition
                : RegionSelection.SnipAction.Copy;
            if (root.action !== desired)
                root.action = desired;
        }
    }

    Rectangle {
        visible: root.supportsActionSwitch
        Layout.alignment: Qt.AlignVCenter
        Layout.leftMargin: 4
        Layout.rightMargin: 4
        implicitWidth: 1
        implicitHeight: 22
        radius: 1
        color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.35)
    }

    ToolbarTabBar {
        id: shapeTabBar
        tabButtonList: [
            {"icon": "activity_zone", "name": Translation.tr("Rect")},
            {"icon": "gesture", "name": Translation.tr("Circle")}
        ]

        function syncFromMode() {
            const targetIdx = root.selectionMode === RegionSelection.SelectionMode.RectCorners ? 0 : 1;
            if (currentIndex !== targetIdx)
                setCurrentIndex(targetIdx);
        }

        Component.onCompleted: syncFromMode()
        Connections {
            target: root
            function onSelectionModeChanged() {
                shapeTabBar.syncFromMode();
            }
        }
        onCurrentIndexChanged: {
            const desired = currentIndex === 0
                ? RegionSelection.SelectionMode.RectCorners
                : RegionSelection.SelectionMode.Circle;
            if (root.selectionMode !== desired)
                root.selectionMode = desired;
        }
    }
}
