import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets.widgetCanvas

AbstractWidget {
    id: root

    required property string configEntryName
    required property int screenWidth
    required property int screenHeight
    required property int scaledScreenWidth
    required property int scaledScreenHeight
    required property real wallpaperScale
    property bool visibleWhenLocked: false
    property var configEntry: Config.options.background.widgets[configEntryName]
    property string placementStrategy: configEntry.placementStrategy
    property bool useWindowPositioning: false
    property bool isWindowDragging: false
    property real _dragStartX: 0
    property real _dragStartY: 0
    property real _dragLastCommitMs: 0
    property real targetX: Math.max(0, Math.min(configEntry.x, scaledScreenWidth - width))
    property real targetY: Math.max(0, Math.min(configEntry.y, scaledScreenHeight - height))
    property real effectiveX: targetX
    property real effectiveY: targetY
    x: useWindowPositioning ? 0 : effectiveX
    y: useWindowPositioning ? 0 : effectiveY
    animateXPos: !useWindowPositioning
    animateYPos: !useWindowPositioning
    visible: opacity > 0
    opacity: (GlobalStates.screenLocked && !visibleWhenLocked) ? 0 : 1
    Behavior on opacity {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }
    scale: (draggable && containsPress && !useWindowPositioning) ? 1.05 : 1
    Behavior on scale {
        animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
    }

    draggable: placementStrategy === "free" && !GlobalStates.screenLocked
    drag.target: (!useWindowPositioning && draggable) ? root : undefined
    onPressed: mouse => {
        if (useWindowPositioning && draggable) {
            _dragStartX = mouse.x;
            _dragStartY = mouse.y;
            _dragLastCommitMs = 0;
            isWindowDragging = true;
        }
    }
    onPositionChanged: mouse => {
        if (!useWindowPositioning || !isWindowDragging)
            return;
        // Pace layer-shell margin updates to ~60Hz so the compositor finishes moving
        // the surface between samples instead of accumulating stale local coordinates.
        const now = Date.now();
        if (now - _dragLastCommitMs < 16)
            return;
        _dragLastCommitMs = now;
        const dx = mouse.x - _dragStartX;
        const dy = mouse.y - _dragStartY;
        const maxX = Math.max(0, scaledScreenWidth - width);
        const maxY = Math.max(0, scaledScreenHeight - height);
        root.targetX = Math.max(0, Math.min(root.targetX + dx, maxX));
        root.targetY = Math.max(0, Math.min(root.targetY + dy, maxY));
    }
    onCanceled: {
        isWindowDragging = false;
    }
    onReleased: {
        if (useWindowPositioning) {
            if (isWindowDragging) {
                isWindowDragging = false;
                configEntry.x = root.targetX;
                configEntry.y = root.targetY;
            }
            return;
        }
        root.targetX = root.x;
        root.targetY = root.y;
        configEntry.x = root.targetX;
        configEntry.y = root.targetY;
    }

    property bool needsColText: false
    property color dominantColor: Appearance.colors.colPrimary
    property bool dominantColorIsDark: dominantColor.hslLightness < 0.5
    property color colText: {
        const onNormalBackground = (GlobalStates.screenLocked && Config.options.lock.blur.enable)
        const adaptiveColor = ColorUtils.colorWithLightness(Appearance.colors.colPrimary, (dominantColorIsDark ? 0.8 : 0.12))
        return onNormalBackground ? Appearance.colors.colOnLayer0 : adaptiveColor;
    }

    property bool wallpaperIsVideo: Config.options.background.wallpaperPath.endsWith(".mp4") || Config.options.background.wallpaperPath.endsWith(".webm") || Config.options.background.wallpaperPath.endsWith(".mkv") || Config.options.background.wallpaperPath.endsWith(".avi") || Config.options.background.wallpaperPath.endsWith(".mov")
    property string wallpaperPath: wallpaperIsVideo ? Config.options.background.thumbnailPath : Config.options.background.wallpaperPath
    
    onWallpaperPathChanged: refreshPlacementIfNeeded()
    onPlacementStrategyChanged: refreshPlacementIfNeeded()
    Connections {
        target: Config
        function onReadyChanged() { refreshPlacementIfNeeded() }
    }
    function refreshPlacementIfNeeded() {
        if (!Config.ready) return;
        if (root.placementStrategy === "free" && !root.needsColText) return;
        leastBusyRegionProc.wallpaperPath = root.wallpaperPath;
        leastBusyRegionProc.running = false;
        leastBusyRegionProc.running = true;
    }
    Process {
        id: leastBusyRegionProc
        property string wallpaperPath: root.wallpaperPath
        // TODO: make these less arbitrary
        property int contentWidth: 300
        property int contentHeight: 300
        property int horizontalPadding: 200
        property int verticalPadding: 200
        command: ["bash", FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/images/least-busy-region-venv.sh")) // Comments to force the formatter to break lines
            , "--screen-width", Math.round(root.scaledScreenWidth) //
            , "--screen-height", Math.round(root.scaledScreenHeight) //
            , "--width", contentWidth //
            , "--height", contentHeight //
            , "--horizontal-padding", horizontalPadding //
            , "--vertical-padding", verticalPadding //
            , wallpaperPath //
            , ...(root.placementStrategy === "mostBusy" ? ["--busiest"] : [])
            // "--visual-output",
        ]
        stdout: StdioCollector {
            id: leastBusyRegionOutputCollector
            onStreamFinished: {
                const output = leastBusyRegionOutputCollector.text;
                // console.log("[Background] Least busy region output:", output)
                if (output.length === 0) return;
                const parsedContent = JSON.parse(output);
                root.dominantColor = parsedContent.dominant_color || Appearance.colors.colPrimary;
                if (root.placementStrategy === "free") return;
                const maxX = Math.max(0, root.scaledScreenWidth - root.width);
                const maxY = Math.max(0, root.scaledScreenHeight - root.height);
                root.targetX = Math.max(0, Math.min(parsedContent.center_x * root.wallpaperScale - root.width / 2, maxX));
                root.targetY = Math.max(0, Math.min(parsedContent.center_y * root.wallpaperScale - root.height / 2, maxY));
            }
        }
    }
}
