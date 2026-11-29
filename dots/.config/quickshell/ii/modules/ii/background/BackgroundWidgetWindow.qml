import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.modules.common

// Hosts a single desktop background widget (clock / weather) in its own tight
// PanelWindow so widget repaints (e.g. CookieClock canvas & time ticks) do not
// force multi-buffered 4K Wayland swapchains on the full-screen wallpaper surface.
PanelWindow {
    id: win

    required property var widgetItem
    required property real parallaxX
    required property real parallaxY
    required property bool blurScaleAnimating
    required property bool wallpaperVisible
    property string layerNamespace: "quickshell:backgroundWidget"
    property int shadowPadding: 32

    readonly property real desiredLeft: animatedX + parallaxX - shadowPadding
    readonly property real desiredTop: animatedY + parallaxY - shadowPadding

    property real animatedX: widgetItem ? widgetItem.effectiveX : 0
    property real animatedY: widgetItem ? widgetItem.effectiveY : 0

    Behavior on animatedX {
        enabled: !(win.widgetItem?.isWindowDragging ?? false)
        animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
    }
    Behavior on animatedY {
        enabled: !(win.widgetItem?.isWindowDragging ?? false)
        animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
    }

    visible: wallpaperVisible && (widgetItem?.visible ?? false)
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: (GlobalStates.screenLocked && !blurScaleAnimating) ? WlrLayer.Overlay : WlrLayer.Bottom
    WlrLayershell.namespace: layerNamespace
    color: "transparent"

    anchors {
        top: true
        left: true
    }

    margins {
        left: Math.max(0, Math.round(win.desiredLeft))
        top: Math.max(0, Math.round(win.desiredTop))
    }

    implicitWidth: Math.max(1, Math.ceil((widgetItem?.implicitWidth ?? 0) + shadowPadding * 2))
    implicitHeight: Math.max(1, Math.ceil((widgetItem?.implicitHeight ?? 0) + shadowPadding * 2))

    default property alias content: container.data

    Item {
        id: container
        anchors.fill: parent
    }

    Binding {
        target: win.widgetItem
        property: "x"
        value: win.shadowPadding + (win.desiredLeft - win.margins.left)
        when: win.widgetItem !== null
    }
    Binding {
        target: win.widgetItem
        property: "y"
        value: win.shadowPadding + (win.desiredTop - win.margins.top)
        when: win.widgetItem !== null
    }
}
