pragma ComponentBehavior: Bound
pragma Singleton
import qs.modules.common
import qs.modules.common.utils
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import Qt.labs.synchronizer
import Quickshell

Singleton {
    id: root

    enum Action {
        Copy,
        Edit,
        Search,
        CharRecognition,
        Record,
        RecordWithSound
    }

    property string imageSearchEngineBaseUrl: Config.options.search.imageSearch.imageSearchEngineBaseUrl
    property string fileUploadApiEndpoint: "https://uguu.se/upload"

    function getCommand(x, y, width, height, screenshotPath, action, saveDir = "") {
        // Set command for action
        const rawX = Math.round(x);
        const rawY = Math.round(y);
        const rx = Math.max(0, rawX);
        const ry = Math.max(0, rawY);
        const rw = Math.max(1, Math.round(width) + Math.min(0, rawX));
        const rh = Math.max(1, Math.round(height) + Math.min(0, rawY));
        const escapedScreenshotPath = StringUtils.shellSingleQuoteEscape(screenshotPath);
        const cropBase = `magick '${escapedScreenshotPath}' `
            + `-crop ${rw}x${rh}+${rx}+${ry} +repage`
        const cropFastPngToStdout = `${cropBase} -define png:compression-level=1 png:-`
        const cropUncompressedPngToStdout = `${cropBase} -define png:compression-level=0 png:-`
        const cropFastInPlace = `${cropBase} -define png:compression-level=1 'png:${escapedScreenshotPath}'`
        const cropUncompressedInPlace = `${cropBase} -define png:compression-level=0 'png:${escapedScreenshotPath}'`
        const cleanup = `rm -f '${escapedScreenshotPath}'`
        const slurpRegion = `${rx},${ry} ${rw}x${rh}`
        const uploadAndGetUrl = (filePath) => {
            return `curl -sF files[]=@'${StringUtils.shellSingleQuoteEscape(filePath)}' ${root.fileUploadApiEndpoint} | jq -r '.files[0].url'`
        }
        const annotationCommand = `${Config.options.regionSelector.annotation.useSatty ? "satty" : "swappy"} -f -`;
        switch (action) {
            case ScreenshotAction.Action.Copy:
                if (saveDir === "") {
                    // not saving the screenshot, just copy to clipboard
                    return ["bash", "-c", `${cropFastPngToStdout} | wl-copy --type image/png && ${cleanup}`]
                }
                return [
                    "bash", "-c",
                    `mkdir -p '${StringUtils.shellSingleQuoteEscape(saveDir)}' && \
                    saveFileName="screenshot-$(date '+%Y-%m-%d_%H.%M.%S').png" && \
                    savePath="${saveDir}/$saveFileName" && \
                    ${cropFastPngToStdout} | tee >(wl-copy --type image/png) > "$savePath" && \
                    ${cleanup}`
                ]
            case ScreenshotAction.Action.Edit:
                return ["bash", "-c", `${cropUncompressedPngToStdout} | ${annotationCommand} && ${cleanup}`]
            case ScreenshotAction.Action.Search:
                return ["bash", "-c", `${cropFastInPlace} && xdg-open "${root.imageSearchEngineBaseUrl}$(${uploadAndGetUrl(screenshotPath)})" && ${cleanup}`]
            case ScreenshotAction.Action.CharRecognition:
                return ["bash", "-c", `${cropUncompressedInPlace} && bash '${StringUtils.shellSingleQuoteEscape(Directories.scriptPath)}/images/ocr-image-venv.sh' --image '${escapedScreenshotPath}' | wl-copy && ${cleanup}`]
            case ScreenshotAction.Action.Record:
                return ["bash", "-c", `bash ${Directories.recordScriptPath} --region '${slurpRegion}'`]
            case ScreenshotAction.Action.RecordWithSound:
                return ["bash", "-c", `bash ${Directories.recordScriptPath} --region '${slurpRegion}' --sound`]
            default:
                console.warn("[Region Selector] Unknown snip action, skipping snip.");
                return;
        }
    }
}
