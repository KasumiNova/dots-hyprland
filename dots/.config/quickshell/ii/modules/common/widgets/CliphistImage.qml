import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.modules.common.functions
import Qt5Compat.GraphicalEffects
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

Rectangle {
    id: root
    readonly property real outputScale: Math.max(1, Hyprland.monitorFor(root.QsWindow.window?.screen)?.scale ?? Screen.devicePixelRatio ?? 1)

    property string entry
    property real maxWidth
    property real maxHeight
    property bool blur: false
    property string blurText: "Image hidden"

    property string imageDecodePath: Directories.cliphistDecode
    property string imageDecodeFileName: `${entryNumber}`
    property string imageDecodeFilePath: `${imageDecodePath}/${imageDecodeFileName}`
    property string source: ""
    property string _pendingDecodePath: ""
    property string _decodedPath: ""

    property int entryNumber: {
        if (!root.entry)
            return 0;
        const match = root.entry.match(/^(\d+)\t/);
        return match ? parseInt(match[1]) : 0;
    }
    property int imageWidth: {
        if (!root.entry)
            return 0;
        const match = root.entry.match(/(\d+)x(\d+)/);
        return match ? parseInt(match[1]) : 0;
    }
    property int imageHeight: {
        if (!root.entry)
            return 0;
        const match = root.entry.match(/(\d+)x(\d+)/);
        return match ? parseInt(match[2]) : 0;
    }
    property real scale: {
        if (imageWidth <= 0 || imageHeight <= 0 || root.maxWidth <= 0 || root.maxHeight <= 0)
            return 0;
        return Math.min(root.maxWidth / imageWidth, root.maxHeight / imageHeight, 1);
    }

    color: Appearance.colors.colLayer1
    radius: Appearance.rounding.small
    implicitHeight: Math.round(imageHeight * scale)
    implicitWidth: Math.round(imageWidth * scale)

    function startDecode() {
        if (!root.entry || root.entryNumber <= 0) {
            root.source = "";
            root._decodedPath = "";
            return;
        }
        const targetPath = root.imageDecodeFilePath;
        if (decodeImageProcess.running && root._pendingDecodePath === targetPath)
            return;
        if (root._decodedPath === targetPath && root.source === targetPath)
            return;

        const decodeDir = StringUtils.shellSingleQuoteEscape(root.imageDecodePath);
        const escapedPath = StringUtils.shellSingleQuoteEscape(targetPath);
        const escapedEntry = StringUtils.shellSingleQuoteEscape(root.entry);
        const decodeCmd = Cliphist.cliphistBinary.includes("cliphist")
            ? `printf '%s' '${escapedEntry}' | ${Cliphist.cliphistBinary} decode`
            : `${Cliphist.cliphistBinary} decode ${root.entryNumber}`;

        root._pendingDecodePath = targetPath;
        decodeImageProcess.running = false;
        decodeImageProcess.command = [
            "bash", "-c",
            `mkdir -p '${decodeDir}' && { [ -s '${escapedPath}' ] || { tmp='${escapedPath}.tmp.'$$ && ${decodeCmd} > "$tmp" && [ -s "$tmp" ] && mv -f "$tmp" '${escapedPath}' || { rm -f "$tmp"; exit 1; }; }; }`
        ];
        decodeImageProcess.running = true;
    }

    Component.onCompleted: startDecode()
    onEntryChanged: startDecode()

    Process {
        id: decodeImageProcess
        onExited: (exitCode, exitStatus) => {
            if (root._pendingDecodePath !== root.imageDecodeFilePath)
                return;
            if (exitCode === 0) {
                root._decodedPath = root.imageDecodeFilePath;
                root.source = "";
                root.source = root.imageDecodeFilePath;
            } else {
                console.error("[CliphistImage] Failed to decode image for entry:", root.entry, "exitCode:", exitCode);
                root._decodedPath = "";
                root.source = "";
            }
        }
    }

    layer.enabled: width > 0 && height > 0
    layer.textureSize: Qt.size(Math.max(1, Math.ceil(width * outputScale)), Math.max(1, Math.ceil(height * outputScale)))
    layer.effect: OpacityMask {
        maskSource: Rectangle {
            width: root.width
            height: root.height
            radius: root.radius
        }
    }

    StyledImage {
        id: image
        anchors.fill: parent

        source: root.source ? Qt.resolvedUrl(root.source) : ""
        cache: false
        fillMode: Image.PreserveAspectFit
        antialiasing: true
        asynchronous: true
        sourceSize: Qt.size(
            Math.max(1, Math.ceil(Math.max(root.implicitWidth, 1) * root.outputScale)),
            Math.max(1, Math.ceil(Math.max(root.implicitHeight, 1) * root.outputScale))
        )

        onStatusChanged: {
            if (status === Image.Error && root.source !== "") {
                console.warn("[CliphistImage] Failed to load decoded image:", root.source, "entry:", root.entry);
            }
        }
    }

    Loader {
        id: blurLoader
        active: root.blur
        anchors.fill: image
        sourceComponent: GaussianBlur {
            source: image
            radius: 35
            samples: radius * 2 + 1

            Rectangle {
                anchors.fill: parent
                color: ColorUtils.transparentize(Appearance.colors.colLayer0, 0.5)

                Column {
                    anchors {
                        left: parent.left
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                    }
                    MaterialSymbol {
                        visible: width <= image.width
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "visibility_off"
                        font.pixelSize: 28
                    }
                    StyledText {
                        visible: width <= image.width
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.blurText
                        color: Appearance.colors.colOnSurface
                        font.pixelSize: Appearance.font.pixelSize.smallie
                    }
                }
            }
        }
    }
}
