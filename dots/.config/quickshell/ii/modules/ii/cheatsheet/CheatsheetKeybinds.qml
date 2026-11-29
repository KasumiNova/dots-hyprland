pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import "../../common/functions/CheatsheetKeybindsSearch.js" as CheatsheetSearch
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell

Item {
    id: root
    signal closeRequested()
    signal tabCycleRequested(int delta)

    implicitWidth: (QsWindow?.window?.screen.width ?? 1920) * 0.74
    implicitHeight: (QsWindow?.window?.screen.height ?? 1080) * 0.76

    readonly property string searchQuery: searchInput.text
    readonly property bool isSearching: searchQuery.trim().length > 0

    function focusSearch(selectAll = false) {
        searchInput.forceActiveFocus();
        if (selectAll)
            searchInput.selectAll();
    }

    function clearSearch() {
        searchInput.text = "";
        searchInput.forceActiveFocus();
    }

    function resetSearch() {
        searchInput.text = "";
    }

    readonly property var allSections: {
        // Bind to Translation reactive properties so language reload refreshes labels and pinyin index
        const _tr = Translation.translations;
        const _gen = Translation.generatedTranslations;
        const _lang = Translation.languageCode;
        return CheatsheetSearch.buildCatalog(
            HyprlandKeybinds.keybinds,
            HyprlandKeybinds.keybindCategories,
            text => Translation.tr(text)
        );
    }

    readonly property var filteredSections: CheatsheetSearch.filterCatalog(root.allSections, root.searchQuery)

    readonly property int matchedBindCount: {
        let count = 0;
        for (let i = 0; i < filteredSections.length; i++)
            count += filteredSections[i].items.length;
        return count;
    }

    readonly property int targetColumnCount: {
        if (root.width < 760)
            return 1;
        if (root.width < 1140)
            return 2;
        return 3;
    }

    readonly property var masonryColumns: {
        if (root.filteredSections.length === 0)
            return [];
        const cols = Math.min(root.targetColumnCount, root.filteredSections.length);
        return CheatsheetSearch.distributeIntoColumns(root.filteredSections, cols);
    }

    onSearchQueryChanged: {
        flickable.contentY = 0;
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 16

        // Expressive M3E Search Header (inspired by reference image 2)
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 2
            spacing: 10

            MaterialShapeWrappedMaterialSymbol {
                id: searchBadge
                Layout.alignment: Qt.AlignVCenter
                implicitSize: 46
                iconSize: 22
                shape: {
                    if (root.isSearching && root.filteredSections.length === 0)
                        return MaterialShape.Shape.Cookie4Sided;
                    if (root.isSearching || searchInput.activeFocus)
                        return MaterialShape.Shape.Clover4Leaf;
                    return MaterialShape.Shape.Cookie7Sided;
                }
                text: (root.isSearching && root.filteredSections.length === 0) ? "search_off" : "search"
                color: {
                    if (root.isSearching && root.filteredSections.length === 0)
                        return Appearance.colors.colErrorContainer;
                    if (root.isSearching || searchInput.activeFocus)
                        return Appearance.colors.colPrimaryContainer;
                    return Appearance.colors.colSecondaryContainer;
                }
                colSymbol: {
                    if (root.isSearching && root.filteredSections.length === 0)
                        return Appearance.colors.colOnErrorContainer;
                    if (root.isSearching || searchInput.activeFocus)
                        return Appearance.colors.colOnPrimaryContainer;
                    return Appearance.colors.colOnSecondaryContainer;
                }

                Behavior on color {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }
            }

            Rectangle {
                id: searchPill
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: Math.min(480, Math.max(280, root.width * 0.44))
                implicitHeight: 46
                radius: Appearance.rounding.full
                color: searchInput.activeFocus
                    ? Appearance.colors.colLayer2
                    : Appearance.colors.colLayer1
                border.width: searchInput.activeFocus ? 1.5 : 1
                border.color: {
                    if (root.isSearching && root.filteredSections.length === 0)
                        return Appearance.colors.colError;
                    if (searchInput.activeFocus)
                        return Appearance.colors.colPrimary;
                    return ColorUtils.transparentize(
                        Appearance.colors.colOutlineVariant,
                        Appearance.m3colors.darkmode ? 0.45 : 0.55
                    );
                }

                Behavior on color {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }
                Behavior on border.color {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }

                RowLayout {
                    anchors {
                        fill: parent
                        leftMargin: 18
                        rightMargin: 8
                    }
                    spacing: 8

                    TextField {
                        id: searchInput
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        verticalAlignment: TextInput.AlignVCenter
                        placeholderText: Translation.tr("Search keybinds...")
                        placeholderTextColor: Appearance.colors.colSubtext
                        color: Appearance.colors.colOnSurface
                        selectedTextColor: Appearance.colors.colOnSecondaryContainer
                        selectionColor: Appearance.colors.colSecondaryContainer
                        renderType: Text.NativeRendering
                        background: null
                        leftPadding: 0
                        rightPadding: 0
                        topPadding: 0
                        bottomPadding: 0

                        font {
                            family: Appearance.font.family.main
                            pixelSize: Appearance.font.pixelSize.small
                            hintingPreference: Font.PreferFullHinting
                            variableAxes: Appearance.font.variableAxes.main
                        }

                        ContextMenu.menu: TextEditingContextMenu {
                            editor: searchInput
                        }

                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Escape) {
                                if (searchInput.text.length > 0) {
                                    searchInput.text = "";
                                } else {
                                    root.closeRequested();
                                }
                                event.accepted = true;
                            } else if (event.modifiers === Qt.ControlModifier) {
                                if (event.key === Qt.Key_PageDown || event.key === Qt.Key_Tab) {
                                    root.tabCycleRequested(1);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_PageUp || event.key === Qt.Key_Backtab) {
                                    root.tabCycleRequested(-1);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_F) {
                                    searchInput.selectAll();
                                    event.accepted = true;
                                }
                            }
                        }
                    }

                    // Match count pill while searching
                    Rectangle {
                        visible: root.isSearching
                        Layout.alignment: Qt.AlignVCenter
                        implicitHeight: 24
                        implicitWidth: matchCountLabel.implicitWidth + 16
                        radius: Appearance.rounding.full
                        color: root.matchedBindCount > 0
                            ? Appearance.colors.colSecondaryContainer
                            : Appearance.colors.colErrorContainer

                        Behavior on color {
                            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                        }

                        StyledText {
                            id: matchCountLabel
                            anchors.centerIn: parent
                            text: Translation.tr("%1 matches").arg(root.matchedBindCount)
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.Medium
                            color: root.matchedBindCount > 0
                                ? Appearance.colors.colOnSecondaryContainer
                                : Appearance.colors.colOnErrorContainer
                        }
                    }

                    // Clear button
                    RippleButton {
                        id: clearSearchButton
                        visible: root.isSearching
                        Layout.alignment: Qt.AlignVCenter
                        implicitWidth: 32
                        implicitHeight: 32
                        buttonRadius: Appearance.rounding.full
                        colBackground: "transparent"
                        colBackgroundHover: Appearance.colors.colLayer3Hover
                        colRipple: Appearance.colors.colLayer3Active
                        onClicked: root.clearSearch()

                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            horizontalAlignment: Text.AlignHCenter
                            text: "close"
                            iconSize: 18
                            color: Appearance.colors.colOnSurfaceVariant
                        }

                        StyledToolTip {
                            text: Translation.tr("Clear search")
                        }
                    }
                }
            }
        }

        // Masonry Cards Content Area
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            StyledFlickable {
                id: flickable
                anchors.fill: parent
                clip: true
                visible: root.filteredSections.length > 0
                contentWidth: width
                contentHeight: masonryWrapper.implicitHeight + 12

                Item {
                    id: masonryWrapper
                    width: {
                        const cols = root.masonryColumns.length;
                        const maxAvail = Math.max(0, flickable.width - 12);
                        if (cols <= 1)
                            return Math.min(maxAvail, 560);
                        if (cols === 2)
                            return Math.min(maxAvail, 1020);
                        return maxAvail;
                    }
                    anchors.horizontalCenter: parent.horizontalCenter
                    implicitHeight: masonryRow.implicitHeight

                    RowLayout {
                        id: masonryRow
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: parent.top
                        }
                        spacing: 14

                        Repeater {
                            model: root.masonryColumns
                            delegate: ColumnLayout {
                                id: masonryCol
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                Layout.alignment: Qt.AlignTop
                                spacing: 14

                                Repeater {
                                    model: masonryCol.modelData
                                    delegate: CheatsheetKeybindsCategory {
                                        required property var modelData
                                        sectionData: modelData
                                        searchQuery: root.searchQuery
                                    }
                                }
                            }
                        }
                    }
                }
            }

            ScrollEdgeFade {
                target: flickable
                vertical: true
                visible: flickable.visible
                color: Appearance.colors.colLayer0Base
            }

            // M3E Empty State
            ColumnLayout {
                anchors.centerIn: parent
                visible: root.isSearching && root.filteredSections.length === 0
                spacing: 12

                MaterialShapeWrappedMaterialSymbol {
                    Layout.alignment: Qt.AlignHCenter
                    implicitSize: 72
                    iconSize: 34
                    shape: MaterialShape.Shape.Cookie7Sided
                    text: "search_off"
                    color: Appearance.colors.colSecondaryContainer
                    colSymbol: Appearance.colors.colOnSecondaryContainer
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Translation.tr("No matching keybinds")
                    font.family: Appearance.font.family.title
                    font.pixelSize: Appearance.font.pixelSize.larger
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnSurface
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Translation.tr("Try searching by action name or pinyin")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnSurfaceVariant
                }

                RippleButton {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 4
                    implicitHeight: 38
                    implicitWidth: emptyResetContent.implicitWidth + 28
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colSecondaryContainer
                    colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                    colRipple: Appearance.colors.colSecondaryContainerActive
                    onClicked: root.clearSearch()

                    contentItem: RowLayout {
                        id: emptyResetContent
                        anchors.centerIn: parent
                        spacing: 6

                        MaterialSymbol {
                            text: "restart_alt"
                            iconSize: 18
                            color: Appearance.colors.colOnSecondaryContainer
                        }

                        StyledText {
                            text: Translation.tr("Clear search")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnSecondaryContainer
                        }
                    }
                }
            }
        }
    }
}
