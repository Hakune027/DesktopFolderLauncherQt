import QtQuick

Rectangle {
    id: panel

    property var folderData
    property string expansionDirection: "down"
    property int startIndex: 0
    property int totalItems: 0
    property int itemsRevision: 0
    property int baseColumns: 1
    property int baseRows: 1
    property int iconSize: 64
    property int cellSize: 100
    property int verticalCellSize: 100
    property int edgePadding: 20
    property bool expanded: false
    property bool visualExpanded: false
    property bool sharedTransitionActive: false
    property int sharedTransitionCount: 0
    property real secondaryIconsOpacity: 0
    property bool showIconNames: true
    property bool showIconBorder: false
    property bool doubleClickToLaunch: false
    property string iconTone: "original"
    property color labelColor: "white"
    property bool lightTheme: false
    property color surfaceColor: "transparent"
    property int surfaceRadius: 0
    property int surfaceBorderWidth: 0
    property color surfaceBorderColor: "transparent"
    property bool showInnerBorder: false
    property color innerBorderColor: "transparent"

    readonly property int overflowCount: Math.max(0, totalItems - startIndex)
    readonly property bool horizontal: expansionDirection === "left"
                                       || expansionDirection === "right"
    readonly property int panelColumns: horizontal
                                        ? Math.max(1, Math.ceil(overflowCount / Math.max(1, baseRows)))
                                        : Math.max(1, baseColumns)
    readonly property int panelRows: horizontal
                                     ? Math.max(1, baseRows)
                                     : Math.max(1, Math.ceil(overflowCount / Math.max(1, baseColumns)))
    readonly property int gridWidth: panelColumns * iconSize
                                     + Math.max(0, panelColumns - 1) * (cellSize - iconSize)
    readonly property int gridHeight: panelRows * iconSize
                                      + Math.max(0, panelRows - 1) * (verticalCellSize - iconSize)

    signal collapseRequested()
    signal contextMenuStateChanged(bool open)
    signal iconDragStarted(int globalIndex)

    onExpandedChanged: {
        if (expanded) {
            secondaryFadeOut.stop();
            secondaryFadeIn.restart();
        } else {
            secondaryFadeIn.stop();
            secondaryFadeOut.restart();
        }
    }

    function slotForIndex(globalIndex) {
        let offset = globalIndex - startIndex;
        if (expansionDirection === "up") {
            let row = panelRows - 1 - Math.floor(offset / panelColumns);
            return row * panelColumns + offset % panelColumns;
        }
        if (expansionDirection === "left") {
            let column = panelColumns - 1 - Math.floor(offset / panelRows);
            return (offset % panelRows) * panelColumns + column;
        }
        if (expansionDirection === "right") {
            let column = Math.floor(offset / panelRows);
            return (offset % panelRows) * panelColumns + column;
        }
        return offset;
    }

    function indexForPosition(x, y) {
        let column = Math.max(0, Math.min(panelColumns - 1,
                                         Math.round(x / cellSize)));
        let row = Math.max(0, Math.min(panelRows - 1,
                                      Math.round(y / verticalCellSize)));
        let offset = 0;
        if (expansionDirection === "up")
            offset = (panelRows - 1 - row) * panelColumns + column;
        else if (expansionDirection === "left")
            offset = (panelColumns - 1 - column) * panelRows + row;
        else if (expansionDirection === "right")
            offset = column * panelRows + row;
        else
            offset = row * panelColumns + column;
        return startIndex + offset;
    }

    width: gridWidth + edgePadding * 2
    height: gridHeight + edgePadding * 2
    visible: visualExpanded && overflowCount > 0
    color: surfaceColor
    radius: surfaceRadius
    border.width: surfaceBorderWidth
    border.color: surfaceBorderColor
    clip: true

    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: Math.max(0, panel.radius - 1)
        color: "transparent"
        border.width: 1
        border.color: panel.innerBorderColor
        visible: panel.showInnerBorder
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        enabled: panel.expanded
        onClicked: panel.collapseRequested()
    }

    SequentialAnimation {
        id: secondaryFadeIn
        PauseAnimation { duration: 90 }
        NumberAnimation {
            target: panel
            property: "secondaryIconsOpacity"
            to: 1
            duration: 230
            easing.type: Easing.InOutSine
        }
    }

    NumberAnimation {
        id: secondaryFadeOut
        target: panel
        property: "secondaryIconsOpacity"
        to: 0
        duration: 200
        easing.type: Easing.InOutSine
    }

    Item {
        x: panel.edgePadding
        y: panel.edgePadding
        width: panel.gridWidth
        height: panel.gridHeight

        Repeater {
            // Do not keep a second, hidden AppIcon tree alive while the
            // overflow window is collapsed.
            model: panel.visualExpanded ? panel.overflowCount : 0

            delegate: AppIcon {
                readonly property int globalIndex: panel.startIndex + index
                readonly property bool sharedTransitionIcon:
                    index < panel.sharedTransitionCount
                item: {
                    panel.itemsRevision;
                    return panel.folderData
                            ? panel.folderData.items.itemAt(globalIndex) : null;
                }
                itemIndex: globalIndex
                layoutOpacity: sharedTransitionIcon
                               ? (panel.expanded && !panel.sharedTransitionActive ? 1 : 0)
                               : panel.secondaryIconsOpacity
                animateLayoutOpacity: false
                iconSize: panel.iconSize
                cellSize: panel.cellSize
                verticalCellSize: panel.verticalCellSize
                showName: panel.showIconNames
                labelColor: panel.labelColor
                lightTheme: panel.lightTheme
                showIconBorder: panel.showIconBorder
                iconTone: panel.iconTone
                indexedLayout: true
                layoutIndex: panel.slotForIndex(globalIndex)
                layoutColumns: panel.panelColumns
                layoutRows: panel.panelRows
                horizontalLayout: false
                draggable: true
                globalDragTracking: true
                globalDragActive: dragController.active
                                  && dragController.folderData === panel.folderData
                                  && dragController.itemIndex === globalIndex
                animateEntry: false
                doubleClickToLaunch: panel.doubleClickToLaunch

                onContextMenuOpenChanged: panel.contextMenuStateChanged(contextMenuOpen)
                onOpenRequest: if (item) item.open()
                onOpenLocationRequest: function(path) {
                    if (panel.folderData)
                        panel.folderData.openLocation(path);
                }
                onRemoveRequest: function(globalIndex) {
                    if (panel.folderData)
                        panel.folderData.removeFile(globalIndex);
                }
                onDragStarted: function(globalIndex) {
                    panel.iconDragStarted(globalIndex);
                }
            }
        }
    }
}
