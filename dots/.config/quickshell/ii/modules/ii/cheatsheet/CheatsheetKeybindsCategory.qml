pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import "../../common/functions/CheatsheetKeybindsSearch.js" as CheatsheetSearch
import QtQuick
import QtQuick.Layouts
import Quickshell

Rectangle {
    id: root
    required property var sectionData
    property string searchQuery: ""
    readonly property bool isFiltering: searchQuery.trim().length > 0
    readonly property var items: sectionData?.items ?? []

    property real cardPaddingH: 18
    property real cardPaddingV: 16
    property real maxBindWidth: 0

    onSectionDataChanged: {
        root.maxBindWidth = 0;
    }

    Layout.fillWidth: true
    implicitHeight: cardContent.implicitHeight + cardPaddingV * 2
    radius: Appearance.rounding.large
    color: Appearance.colors.colLayer1
    border.width: 1
    border.color: ColorUtils.transparentize(
        Appearance.colors.colOutlineVariant,
        Appearance.m3colors.darkmode ? 0.55 : 0.65
    )

    Behavior on color {
        ColorAnimation {
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Easing.OutCubic
        }
    }

    // Preserved symbol maps for Nerd Font / macOS / Fn / Mouse icon options
    property var macSymbolMap: ({
        "Ctrl": "󰘴",
        "Alt": "󰘵",
        "Shift": "󰘶",
        "Space": "󱁐",
        "Tab": "↹",
        "Equal": "󰇼",
        "Minus": "",
        "Print": "",
        "BackSpace": "󰭜",
        "Delete": "⌦",
        "Return": "󰌑",
        "Period": ".",
        "Escape": "⎋"
    })
    property var functionSymbolMap: ({
        "F1": "󱊫",
        "F2": "󱊬",
        "F3": "󱊭",
        "F4": "󱊮",
        "F5": "󱊯",
        "F6": "󱊰",
        "F7": "󱊱",
        "F8": "󱊲",
        "F9": "󱊳",
        "F10": "󱊴",
        "F11": "󱊵",
        "F12": "󱊶",
    })
    property var mouseSymbolMap: ({
        "mouse_up": "󱕐",
        "mouse_down": "󱕑",
        "mouse:272": "L󰍽",
        "mouse:273": "R󰍽",
        "Scroll ↑/↓": "󱕒",
        "Page_↑/↓": "⇞/⇟",
    })

    property var keyBlacklist: ["SUPER_L", "SUPER_R"]
    property var keySubstitutions: Object.assign({
            "Super": "",
            "mouse_up": "Scroll ↑",
            "mouse_down": "Scroll ↓",
            "mouse:272": "LMB",
            "mouse:273": "RMB",
            "mouse:275": "MouseBack",
            "Slash": "/",
            "Hash": "#",
            "Return": "Enter",
        },
        !!Config.options.cheatsheet.superKey ? {
            "Super": Config.options.cheatsheet.superKey,
        } : {},
        Config.options.cheatsheet.useMacSymbol ? macSymbolMap : {},
        Config.options.cheatsheet.useFnSymbol ? functionSymbolMap : {},
        Config.options.cheatsheet.useMouseSymbol ? mouseSymbolMap : {},
    )

    readonly property real keyFontSize: Config.options.cheatsheet.fontSize.key || Appearance.font.pixelSize.smaller
    readonly property real commentFontSize: Config.options.cheatsheet.fontSize.comment || Appearance.font.pixelSize.smallie
    readonly property color keyFaceColor: Appearance.colors.colSecondaryContainer
    readonly property color keyTextColor: Appearance.colors.colOnSecondaryContainer
    readonly property color keyBorderColor: ColorUtils.mix(
        Appearance.colors.colSecondaryContainer,
        Appearance.m3colors.darkmode ? Appearance.colors.colLayer0Base : Appearance.colors.colOutline,
        Appearance.m3colors.darkmode ? 0.55 : 0.72
    )

    function modMaskToStringList(modMask: int): list<string> {
        var list = [];
        if (modMask & (1 << 2)) list.push("Ctrl");
        if (modMask & (1 << 6)) list.push("Super");
        if (modMask & (1 << 0)) list.push("Shift");
        if (modMask & (1 << 3)) list.push("Alt");
        if (modMask & (1 << 1)) list.push("Caps");
        if (modMask & (1 << 4)) list.push("Mod2");
        if (modMask & (1 << 5)) list.push("Mod3");
        if (modMask & (1 << 7)) list.push("Mod5");
        return list;
    }

    function transformKey(key: string): string {
        const replaced = root.keySubstitutions[key] || key;
        if (replaced === "1")
            return Translation.tr("<Number>");
        if (replaced === "Left")
            return Translation.tr("<Direction>");
        return replaced;
    }

    function buildKeyTokens(bind): var {
        const tokens = [];
        const rawMods = root.modMaskToStringList(bind.modmask || 0);
        const modLabels = rawMods.map(mod => root.transformKey(mod));

        if (modLabels.length > 0) {
            if (Config.options.cheatsheet.splitButtons) {
                for (let i = 0; i < modLabels.length; i++)
                    tokens.push(modLabels[i]);
            } else {
                tokens.push(modLabels.join(" "));
            }
        }

        const keyStr = String(bind.key ?? "");
        if (keyStr.length > 0 && !root.keyBlacklist.includes(keyStr)) {
            tokens.push(root.transformKey(keyStr));
        }

        return tokens;
    }

    ColumnLayout {
        id: cardContent
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            leftMargin: root.cardPaddingH
            rightMargin: root.cardPaddingH
            topMargin: root.cardPaddingV
        }
        spacing: 12

        // M3E Category Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Rectangle {
                implicitWidth: 32
                implicitHeight: 32
                radius: Appearance.rounding.small
                color: Appearance.colors.colSecondaryContainer

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: root.sectionData?.icon || "keyboard_command_key"
                    iconSize: 19
                    fill: 1
                    color: Appearance.colors.colOnSecondaryContainer
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: root.sectionData?.displayCategory || ""
                font.family: Appearance.font.family.title
                font.pixelSize: Appearance.font.pixelSize.large
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnSurface
                elide: Text.ElideRight
            }

            Rectangle {
                implicitHeight: 22
                implicitWidth: Math.max(26, countBadgeText.implicitWidth + 14)
                radius: Appearance.rounding.full
                color: root.isFiltering
                    ? Appearance.colors.colPrimaryContainer
                    : Appearance.colors.colLayer2

                Behavior on color {
                    ColorAnimation {
                        duration: Appearance.animation.elementMoveFast.duration
                        easing.type: Easing.OutCubic
                    }
                }

                StyledText {
                    id: countBadgeText
                    anchors.centerIn: parent
                    text: root.items.length
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.weight: Font.Medium
                    color: root.isFiltering
                        ? Appearance.colors.colOnPrimaryContainer
                        : Appearance.colors.colOnLayer1
                }
            }
        }

        // Keybind rows
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 3

            Repeater {
                model: root.items
                delegate: BindLine {
                    required property var modelData
                    itemData: modelData
                }
            }
        }
    }

    component BindLine: Rectangle {
        id: bindLine
        required property var itemData
        readonly property var keyTokens: root.buildKeyTokens(itemData.bind)
        readonly property real clampedAlignWidth: cardContent.width > 0
            ? Math.min(root.maxBindWidth, Math.max(128, cardContent.width * 0.50))
            : root.maxBindWidth

        Layout.fillWidth: true
        implicitHeight: rowLayout.implicitHeight + 10
        radius: Appearance.rounding.small
        color: rowHover.hovered ? Appearance.colors.colLayer2Hover : "transparent"

        Behavior on color {
            ColorAnimation {
                duration: Appearance.animation.elementMoveFast.duration
                easing.type: Easing.OutCubic
            }
        }

        HoverHandler {
            id: rowHover
        }

        RowLayout {
            id: rowLayout
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                leftMargin: 6
                rightMargin: 6
            }
            spacing: 14

            Item {
                id: keySlot
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: Math.max(bindLine.clampedAlignWidth, keyRow.implicitWidth)
                implicitWidth: Math.max(bindLine.clampedAlignWidth, keyRow.implicitWidth)
                implicitHeight: keyRow.implicitHeight

                Row {
                    id: keyRow
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4

                    function reportWidth() {
                        if (implicitWidth > root.maxBindWidth)
                            root.maxBindWidth = implicitWidth;
                    }
                    Component.onCompleted: reportWidth()
                    onImplicitWidthChanged: reportWidth()

                    Repeater {
                        model: bindLine.keyTokens
                        delegate: Row {
                            id: tokenWrapper
                            required property int index
                            required property string modelData
                            anchors.verticalCenter: keyRow.verticalCenter
                            spacing: 4

                            StyledText {
                                visible: tokenWrapper.index > 0
                                anchors.verticalCenter: tokenWrapper.verticalCenter
                                text: "+"
                                font.pixelSize: Math.max(10, root.keyFontSize - 2)
                                font.weight: Font.Medium
                                color: ColorUtils.transparentize(Appearance.colors.colOnSurfaceVariant, 0.3)
                            }

                            KeyboardKey {
                                anchors.verticalCenter: tokenWrapper.verticalCenter
                                key: tokenWrapper.modelData
                                pixelSize: root.keyFontSize
                                keyColor: root.keyFaceColor
                                borderColor: root.keyBorderColor
                                textColor: root.keyTextColor
                                borderWidth: 1
                                extraBottomBorderWidth: 2
                                borderRadius: Appearance.rounding.verysmall
                                horizontalPadding: 7
                                verticalPadding: 2
                                minWidth: Math.max(24, root.keyFontSize + 12)
                                fontWeight: Font.Medium
                            }
                        }
                    }
                }
            }

            StyledText {
                id: descriptionText
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                font.pixelSize: root.commentFontSize
                color: Appearance.colors.colOnSurface
                wrapMode: Text.WordWrap
                textFormat: root.isFiltering ? Text.RichText : Text.PlainText
                text: root.isFiltering
                    ? CheatsheetSearch.highlightText(
                        bindLine.itemData.displayDescription,
                        root.searchQuery,
                        Appearance.colors.colPrimary
                    )
                    : bindLine.itemData.displayDescription
            }
        }
    }
}
