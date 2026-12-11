import QtQuick
import QtQuick.Window

Window {
    id: root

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
    property bool showIconNames: true
    property bool showIconBorder: false
    property bool doubleClickToLaunch: false
    property string iconTone: "original"
    property color labelColor: "white"
    property bool lightTheme: false
    property bool frostedGlassEnabled: false
    property color surfaceColor: "transparent"
    property int surfaceRadius: 0
    property int surfaceBorderWidth: 0
    property color surfaceBorderColor: "transparent"
    property bool showInnerBorder: false
    property color innerBorderColor: "transparent"
    property real revealProgress: expanded ? 1 : 0
    property bool nativeDropRegistered: false

    signal collapseRequested()
    signal contextMenuStateChanged(bool open)
    signal iconDragStarted(int globalIndex)

    function applyWindowEffects() {
        if (typeof windowEffects === "undefined" || !root.visible)
            return;
        windowEffects.applyFrostedGlass(root, root.frostedGlassEnabled,
                                        root.lightTheme, false,
                                        root.surfaceRadius);
    }

    function indexAtGlobalPosition(globalX, globalY) {
        if (!root.visualExpanded)
            return -1;
        if (globalX < root.x || globalY < root.y
                || globalX >= root.x + root.width
                || globalY >= root.y + root.height)
            return -1;

        let localX = Math.max(0, Math.min(panel.gridWidth - 1,
                                          globalX - root.x - root.edgePadding));
        let localY = Math.max(0, Math.min(panel.gridHeight - 1,
                                          globalY - root.y - root.edgePadding));

        let column = Math.max(0, Math.min(panel.panelColumns - 1,
                                          Math.floor(localX / root.cellSize)));
        let row = Math.max(0, Math.min(panel.panelRows - 1,
                                       Math.floor(localY / root.verticalCellSize)));

        let offset;
        if (root.expansionDirection === "up")
            offset = (panel.panelRows - 1 - row) * panel.panelColumns + column;
        else if (root.expansionDirection === "left")
            offset = (panel.panelColumns - 1 - column) * panel.panelRows + row;
        else if (root.expansionDirection === "right")
            offset = column * panel.panelRows + row;
        else
            offset = row * panel.panelColumns + column;

        // The last row/column can contain unused cells. Treat them as an
        // append-to-overflow target instead of rejecting an otherwise valid
        // drop inside the expanded panel.
        return Math.min(root.totalItems - 1, root.startIndex + offset);
    }

    function iconRectForIndex(globalIndex) {
        let slot = panel.slotForIndex(globalIndex);
        let iconMargin = root.showIconBorder
                ? Math.max(6, root.iconSize * 0.13)
                : Math.max(2, root.iconSize * 0.04);
        return {
            "x": root.x + root.edgePadding
                 + (slot % panel.panelColumns) * root.cellSize + iconMargin,
            "y": root.y + root.edgePadding
                 + Math.floor(slot / panel.panelColumns) * root.verticalCellSize
                 + iconMargin,
            "width": root.iconSize - iconMargin * 2,
            "height": root.iconSize - iconMargin * 2
        };
    }

    width: panel.width
    height: panel.height
    visible: visualExpanded && totalItems > startIndex
    // QML item opacity cannot fade the native blur-behind surface. In glass
    // mode animate the HWND as a whole so the backdrop, tint, border and
    // content appear and disappear together.
    opacity: frostedGlassEnabled ? revealProgress : 1
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint
           | Qt.WindowDoesNotAcceptFocus

    Behavior on revealProgress {
        NumberAnimation {
            duration: 310
            easing.type: Easing.OutCubic
        }
    }

    FolderOverflowPanel {
        id: panel
        folderData: root.folderData
        expansionDirection: root.expansionDirection
        startIndex: root.startIndex
        totalItems: root.totalItems
        itemsRevision: root.itemsRevision
        baseColumns: root.baseColumns
        baseRows: root.baseRows
        iconSize: root.iconSize
        cellSize: root.cellSize
        verticalCellSize: root.verticalCellSize
        edgePadding: root.edgePadding
        expanded: root.expanded
        visualExpanded: root.visualExpanded
        sharedTransitionActive: root.sharedTransitionActive
        sharedTransitionCount: root.sharedTransitionCount
        showIconNames: root.showIconNames
        showIconBorder: root.showIconBorder
        doubleClickToLaunch: root.doubleClickToLaunch
        iconTone: root.iconTone
        labelColor: root.labelColor
        lightTheme: root.lightTheme
        surfaceColor: root.surfaceColor
        surfaceRadius: root.surfaceRadius
        surfaceBorderWidth: root.surfaceBorderWidth
        surfaceBorderColor: root.surfaceBorderColor
        showInnerBorder: root.showInnerBorder
        innerBorderColor: root.innerBorderColor
        // Native window opacity performs the fade in glass mode. Keep the
        // existing item-level fade for fully transparent/non-glass surfaces.
        opacity: root.frostedGlassEnabled ? 1 : root.revealProgress
        transform: Scale {
            origin.x: root.expansionDirection === "left" ? panel.width
                      : root.expansionDirection === "right" ? 0 : panel.width / 2
            origin.y: root.expansionDirection === "up" ? panel.height
                      : root.expansionDirection === "down" ? 0 : panel.height / 2
            xScale: root.expansionDirection === "left"
                    || root.expansionDirection === "right"
                    ? 0.96 + root.revealProgress * 0.04 : 1
            yScale: root.expansionDirection === "up"
                    || root.expansionDirection === "down"
                    ? 0.96 + root.revealProgress * 0.04 : 1
        }

        onCollapseRequested: root.collapseRequested()
        onContextMenuStateChanged: function(open) {
            root.contextMenuStateChanged(open);
        }
        onIconDragStarted: function(globalIndex) {
            root.iconDragStarted(globalIndex);
        }
    }

    onWidthChanged: if (visible && frostedGlassEnabled) Qt.callLater(applyWindowEffects)
    onHeightChanged: if (visible && frostedGlassEnabled) Qt.callLater(applyWindowEffects)
    onSurfaceRadiusChanged: if (visible && frostedGlassEnabled) Qt.callLater(applyWindowEffects)
    onFrostedGlassEnabledChanged: Qt.callLater(applyWindowEffects)
    onLightThemeChanged: Qt.callLater(applyWindowEffects)

    Timer {
        id: dropRegisterTimer
        interval: 380
        repeat: false
        onTriggered: {
            if (root.visible && !root.nativeDropRegistered && root.folderData
                    && typeof dropHandler !== "undefined") {
                dropHandler.registerWindowTarget(root, root.folderData, "addFile");
                root.nativeDropRegistered = true;
            }
        }
    }

    onVisibleChanged: {
        if (visible) {
            Qt.callLater(function() {
                root.applyWindowEffects();
                if (typeof windowEffects !== "undefined")
                    windowEffects.raiseInDesktopLayer(root);
            });
            if (!root.nativeDropRegistered)
                dropRegisterTimer.restart();
        } else {
            dropRegisterTimer.stop();
        }
    }

    onClosing: {
        if (root.nativeDropRegistered && typeof dropHandler !== "undefined") {
            dropHandler.unregisterWindowTarget(root);
            root.nativeDropRegistered = false;
        }
        if (typeof windowEffects !== "undefined")
            windowEffects.applyFrostedGlass(root, false, root.lightTheme, false, -1);
    }
}
