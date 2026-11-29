import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick

Item {
    id: root
    required property var corner
    required property bool fullscreen
    signal cornerActivated(var corner)
    property alias rightVisualMargin: cornerWidget.rightVisualMargin
    property alias bottomVisualMargin: cornerWidget.bottomVisualMargin
    readonly property alias interactionLoader: sidebarCornerOpenInteractionLoader
    readonly property bool interactionActive: sidebarCornerOpenInteractionLoader.active

    implicitHeight: Math.max(Appearance.rounding.screenRounding, sidebarCornerOpenInteractionLoader.implicitHeight)
    implicitWidth: Math.max(Appearance.rounding.screenRounding, sidebarCornerOpenInteractionLoader.implicitWidth)

    RoundCorner {
        id: cornerWidget
        anchors.fill: parent
        corner: root.corner
        implicitSize: Appearance.rounding.screenRounding
    }

    Loader {
        id: sidebarCornerOpenInteractionLoader
        active: {
            if (!Config.options.sidebar.cornerOpen.enable) return false;
            if (root.fullscreen) return false;
            return (Config.options.sidebar.cornerOpen.bottom == cornerWidget.isBottom);
        }
        anchors {
            top: cornerWidget.isTop ? parent.top : undefined
            bottom: cornerWidget.isBottom ? parent.bottom : undefined
            left: cornerWidget.isLeft ? parent.left : undefined
            right: cornerWidget.isRight ? parent.right : undefined
        }

        sourceComponent: FocusedScrollMouseArea {
            id: mouseArea
            implicitWidth: Config.options.sidebar.cornerOpen.cornerRegionWidth
            implicitHeight: Config.options.sidebar.cornerOpen.cornerRegionHeight
            hoverEnabled: true
            onPositionChanged: {
                if (!Config.options.sidebar.cornerOpen.clicklessCornerEnd) return;
                const verticalOffset = Config.options.sidebar.cornerOpen.clicklessCornerVerticalOffset;
                const correctX = (cornerWidget.isRight && mouseArea.mouseX >= mouseArea.width - 2) || (cornerWidget.isLeft && mouseArea.mouseX <= 2);
                const correctY = (cornerWidget.isTop && mouseArea.mouseY > verticalOffset || cornerWidget.isBottom && mouseArea.mouseY < mouseArea.height - verticalOffset);
                if (correctX && correctY)
                    root.cornerActivated(cornerWidget.corner);
            }
            onEntered: {
                if (Config.options.sidebar.cornerOpen.clickless)
                    root.cornerActivated(cornerWidget.corner);
            }
            onPressed: {
                root.cornerActivated(cornerWidget.corner);
            }
            onScrollDown: {
                if (!Config.options.sidebar.cornerOpen.valueScroll)
                    return;
                if (cornerWidget.isLeft)
                    Brightness.decreaseBrightness()
                else {
                    const currentVolume = Audio.value;
                    const step = currentVolume < 0.1 ? 0.01 : 0.02 || 0.2;
                    Audio.sink.audio.volume -= step;
                }
            }
            onScrollUp: {
                if (!Config.options.sidebar.cornerOpen.valueScroll)
                    return;
                if (cornerWidget.isLeft)
                    Brightness.increaseBrightness()
                else {
                    const currentVolume = Audio.value;
                    const step = currentVolume < 0.1 ? 0.01 : 0.02 || 0.2;
                    Audio.sink.audio.volume = Math.min(1, Audio.sink.audio.volume + step);
                }
            }
            onMovedAway: {
                if (!Config.options.sidebar.cornerOpen.valueScroll)
                    return;
                if (cornerWidget.isLeft)
                    GlobalStates.osdBrightnessOpen = false;
                else
                    GlobalStates.osdVolumeOpen = false;
            }

            Loader {
                active: Config.options.sidebar.cornerOpen.visualize
                anchors.fill: parent
                sourceComponent: Rectangle {
                    color: Appearance.colors.colPrimary
                }
            }
        }
    }
}
