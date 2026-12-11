import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Effects

Window {
    id: root

    // 当前文件夹数据对象
    property var folderData
    property var folderSettingsHost
    readonly property bool folderSettingsVisible: folderSettingsHost
                                                  && folderSettingsHost.visible
                                                  && folderSettingsHost.folderData === root.folderData

    property string folderName: folderData ? folderData.name : "开发工具"
    property bool nativeDropRegistered: false

    Connections {
        target: root.folderSettingsHost
        function onVisibleChanged() {
            if (!root.folderSettingsVisible && !root.active && root.overflowExpanded)
                desktopCollapseTimer.restart();
        }
    }

    Menu {
        id: folderContextMenu
        popupType: Popup.Window
        MenuItem {
            text: "重命名"
            onTriggered: renameFolderDialog.open()
        }
        MenuItem {
            text: "文件夹设置"
            onTriggered: {
                if (!root.folderSettingsHost)
                    return;
                root.folderSettingsHost.editingDefaults = false;
                root.folderSettingsHost.folderData = root.folderData;
                root.folderSettingsHost.openForFolderWindow(root);
            }
        }
    }

    Dialog {
        id: renameFolderDialog
        title: "重命名文件夹"
        modal: true
        popupType: Popup.Window
        anchors.centerIn: parent
        width: Math.min(360, root.width + 120)
        standardButtons: Dialog.Ok | Dialog.Cancel

        contentItem: TextField {
            id: renameFolderInput
            width: renameFolderDialog.availableWidth
            placeholderText: "文件夹名称"
            selectByMouse: true
            maximumLength: 80
            onAccepted: renameFolderDialog.accept()
        }

        onOpened: {
            renameFolderInput.text = root.folderData ? root.folderData.name : "";
            renameFolderInput.forceActiveFocus();
            renameFolderInput.selectAll();
        }
        onAccepted: {
            if (root.folderData)
                folderManager.renameFolder(root.folderData.folderId, renameFolderInput.text);
        }
    }

    property int layoutEffectiveSpacing: folderData
                                         ? (folderData.showIconNames
                                            ? folderData.iconSpacing
                                            : Math.max(4, folderData.iconSpacing - 20))
                                         : 36
    property int layoutCellSize: layoutIconSize + layoutEffectiveSpacing
    property int layoutEdgePadding: folderData ? folderData.edgePadding : 20
    property int configuredColumns: folderData ? folderData.gridColumns : 3
    property int configuredRows: folderData ? folderData.gridRows : 2
    property string expansionDirection: folderData ? folderData.expansionDirection : "down"
    property string activeExpansionDirection: "down"
    readonly property string visualExpansionDirection: overflowVisualExpanded
                                                       ? activeExpansionDirection
                                                       : expansionDirection
    property bool horizontalExpansion: visualExpansionDirection === "left"
                                       || visualExpansionDirection === "right"
    property bool overflowEnabled: folderData && folderData.overflowMode
    property int compactVisibleCount: Math.max(0, configuredColumns * configuredRows - 1)
    property int overflowClusterSlot: visualExpansionDirection === "up"
                                      ? Math.max(0, configuredColumns - 1)
                                      : visualExpansionDirection === "left"
                                        ? Math.max(0, (configuredRows - 1) * configuredColumns)
                                        : Math.max(0, configuredColumns * configuredRows - 1)
    property bool overflowExpanded: false
    // Keep the expanded delegates alive until the native geometry animation
    // finishes. Otherwise a transparent folder has no pixels left to show the
    // collapse: overflow icons disappear before the window starts shrinking.
    property bool overflowCollapsing: false
    readonly property bool overflowVisualExpanded: overflowExpanded || overflowCollapsing
    property bool overflowTransitionActive: false
    signal expansionRequested(var window)
    property bool iconContextMenuOpen: false
    property int overflowPreviewRevision: 0
    property real overflowPreviewOpacity: 1
    property int totalItems: folderData ? folderData.itemCount : 0
    property bool hasOverflow: overflowEnabled && totalItems > compactVisibleCount
    property int overflowItemCount: Math.max(0, totalItems - compactVisibleCount)
    readonly property int transitionIconCount: Math.min(12, overflowItemCount)
    property int collapsedSlots: Math.min(totalItems, compactVisibleCount) + (hasOverflow ? 1 : 0)
    function compactSlotForIndex(index) {
        return index >= overflowClusterSlot ? index + 1 : index;
    }
    function compactIndexAtGlobalPosition(globalX, globalY) {
        if (globalX < root.x || globalY < root.y
                || globalX >= root.x + root.width
                || globalY >= root.y + root.height)
            return -1;

        let localX = Math.max(0, Math.min(root.baseGridWidth - 1,
                                          globalX - root.x - root.layoutEdgePadding));
        let localY = Math.max(0, Math.min(root.baseGridHeight - 1,
                                          globalY - root.y - root.layoutHeaderHeight
                                          - root.layoutEdgePadding));

        let column = Math.max(0, Math.min(root.configuredColumns - 1,
                                          Math.floor(localX / root.layoutCellSize)));
        let row = Math.max(0, Math.min(root.configuredRows - 1,
                                       Math.floor(localY / root.layoutVerticalCellSize)));

        let targetSlot = row * root.configuredColumns + column;
        for (let candidate = 0;
             candidate < root.compactVisibleCount; ++candidate) {
            if (root.compactSlotForIndex(candidate) === targetSlot)
                return candidate;
        }
        return -1;
    }
    function overflowClusterContainsGlobalPosition(globalX, globalY) {
        let clusterX = root.x + root.layoutEdgePadding + overflowCluster.x;
        let clusterY = root.y + root.layoutHeaderHeight
                       + root.layoutEdgePadding + overflowCluster.y;
        return globalX >= clusterX && globalX < clusterX + overflowCluster.width
                && globalY >= clusterY && globalY < clusterY + overflowCluster.height;
    }
    function finishCompactDrag(index, globalX, globalY) {
        if (!root.folderData || index < 0 || index >= root.totalItems)
            return;

        let targetIndex = overflowPanel.indexAtGlobalPosition(globalX, globalY);
        if (targetIndex < root.compactVisibleCount
                && root.overflowClusterContainsGlobalPosition(globalX, globalY))
            targetIndex = root.compactVisibleCount;
        else if (targetIndex < root.compactVisibleCount)
            targetIndex = root.compactIndexAtGlobalPosition(globalX, globalY);
        if (targetIndex >= 0 && targetIndex < root.totalItems
                && targetIndex !== index)
            root.folderData.moveItem(index, targetIndex);
    }
    function finishOverflowDrag(index, globalX, globalY) {
        if (!root.folderData || index < root.compactVisibleCount
                || index >= root.totalItems)
            return;

        let targetIndex = root.compactIndexAtGlobalPosition(globalX, globalY);
        if (targetIndex < 0)
            targetIndex = overflowPanel.indexAtGlobalPosition(globalX, globalY);
        if (targetIndex >= 0 && targetIndex < root.totalItems
                && targetIndex !== index)
            root.folderData.moveItem(index, targetIndex);
    }
    function playOverflowTransition(expanding) {
        if (!root.folderData || root.folderData.overflowCover !== ""
                || !root.hasOverflow) {
            root.overflowTransitionActive = false;
            return;
        }

        let origins = [];
        let targets = [];
        let previewSize = root.layoutIconSize * 0.31;
        let clusterScreenX = root.x + root.layoutEdgePadding + overflowCluster.x;
        let clusterScreenY = root.y + root.layoutHeaderHeight
                             + root.layoutEdgePadding + overflowCluster.y;
        let count = root.transitionIconCount;
        for (let i = 0; i < count; ++i) {
            let previewSlot = i % 4;
            let layer = Math.floor(i / 4);
            let layerOffset = Math.min(root.layoutIconSize * 0.06, layer * 1.5);
            origins.push({
                "x": clusterScreenX
                     + root.layoutIconSize * (previewSlot % 2 === 0 ? 0.16 : 0.53)
                     + (layer % 2 === 0 ? layerOffset : -layerOffset),
                "y": clusterScreenY
                     + root.layoutIconSize * (previewSlot < 2 ? 0.16 : 0.53)
                     + (layer % 3 === 0 ? -layerOffset : layerOffset),
                "width": previewSize,
                "height": previewSize
            });
            targets.push(overflowPanel.iconRectForIndex(root.compactVisibleCount + i));
        }
        overflowTransition.play(expanding, origins, targets);
    }
    property int layoutIconSize: folderData ? folderData.iconSize : 64
    property bool showFolderHeader: !folderData || folderData.showFolderName
    property bool showIconLabels: !folderData || folderData.showIconNames
    property int layoutHeaderHeight: showFolderHeader ? 50 : 0
    property int layoutVerticalSpacing: layoutEffectiveSpacing
    property int layoutVerticalCellSize: layoutIconSize + layoutVerticalSpacing
    property int baseGridWidth: configuredColumns * layoutIconSize
                                + Math.max(0, configuredColumns - 1)
                                  * (layoutCellSize - layoutIconSize)
    property int baseGridHeight: configuredRows * layoutIconSize
                                 + Math.max(0, configuredRows - 1) * layoutVerticalSpacing
    property int baseWindowWidth: baseGridWidth + layoutEdgePadding * 2
    property int baseWindowHeight: layoutHeaderHeight + baseGridHeight
                                   + layoutEdgePadding * 2
    property int overflowPanelGap: Math.max(8, Math.min(16, layoutEdgePadding / 2))
    property int targetWindowWidth: baseWindowWidth
    property int targetWindowHeight: baseWindowHeight
    property bool geometryReady: false
    property bool lightTheme: folderData && folderData.backgroundStyle === "white"
    property color foregroundColor: lightTheme ? "#E6202430" : "#F5FFFFFF"
    property color mutedColor: lightTheme ? "#991A1E28" : "#A8FFFFFF"
    property bool frostedGlassEnabled: folderData && folderData.frostedGlass
    readonly property int configuredCornerRadius: folderData ? folderData.cornerRadius : 30
    property string currentBorderStyle: folderData ? folderData.borderStyle : "subtle"

    width: 1
    height: 1

    // 初始隐藏, 等恢复位置后再显示, 避免闪烁 & 位置竞态
    visible: false
    opacity: 0

    // Desktop widgets must remain interactive without becoming the active
    // top-level window. Otherwise Windows raises them above normal apps as
    // soon as the user clicks an icon.
    flags: Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint
           | Qt.WindowDoesNotAcceptFocus

    color: "transparent"

    ParallelAnimation {
        id: windowEnterAnimation
        NumberAnimation { target: root; property: "opacity"; from: 0; to: 1; duration: 220; easing.type: Easing.OutCubic }
        NumberAnimation { target: folder; property: "scale"; from: 0.96; to: 1; duration: 280; easing.type: Easing.OutBack }
    }

    function clampToAvailableScreen() {
        if (!root.screen)
            return;
        let areaX = root.screen.virtualX || 0;
        let areaY = root.screen.virtualY || 0;
        let areaWidth = root.screen.desktopAvailableWidth || root.screen.width || root.width;
        let areaHeight = root.screen.desktopAvailableHeight || root.screen.height || root.height;
        root.x = Math.max(areaX, Math.min(root.x,
                                         areaX + Math.max(0, areaWidth - root.width)));
        root.y = Math.max(areaY, Math.min(root.y,
                                         areaY + Math.max(0, areaHeight - root.height)));
    }

    function applyWindowEffects() {
        if (root.visible && typeof windowEffects !== "undefined")
            windowEffects.applyFrostedGlass(root, root.frostedGlassEnabled,
                                            root.lightTheme, false,
                                            root.configuredCornerRadius);
    }

    function animateToTargetGeometry() {
        if (!geometryReady || typeof windowEffects === "undefined")
            return;
        windowEffects.animateGeometry(root, root.x, root.y,
                                      targetWindowWidth, targetWindowHeight, 240);
    }

    onTargetWindowWidthChanged: if (geometryReady) geometryUpdateTimer.restart()
    onTargetWindowHeightChanged: if (geometryReady) geometryUpdateTimer.restart()

    Timer {
        id: geometryUpdateTimer
        interval: 40
        repeat: false
        onTriggered: root.animateToTargetGeometry()
    }

    onFrostedGlassEnabledChanged: Qt.callLater(applyWindowEffects)
    onLightThemeChanged: Qt.callLater(applyWindowEffects)
    onConfiguredCornerRadiusChanged: if (visible && frostedGlassEnabled) Qt.callLater(applyWindowEffects)
    onWidthChanged: if (visible && frostedGlassEnabled) Qt.callLater(applyWindowEffects)
    onHeightChanged: if (visible && frostedGlassEnabled) Qt.callLater(applyWindowEffects)
    onOverflowEnabledChanged: if (!overflowEnabled) overflowExpanded = false
    onHasOverflowChanged: if (!hasOverflow) overflowExpanded = false
    onOverflowExpandedChanged: {
        let expanding = overflowExpanded;
        overflowTransitionActive = root.folderData
                                   && root.folderData.overflowCover === ""
                                   && root.hasOverflow;
        if (overflowExpanded) {
            overflowCollapsing = false;
            root.expansionRequested(root);
            activeExpansionDirection = expansionDirection;
        } else {
            overflowCollapsing = overflowEnabled && hasOverflow;
        }
        root.playOverflowTransition(expanding);
        geometrySettleTimer.restart();
    }
    Timer {
        id: geometrySettleTimer
        interval: 390
        repeat: false
        onTriggered: {
            if (!root.overflowExpanded) {
                root.overflowCollapsing = false;
            }
        }
    }
    onExpansionDirectionChanged: {
        if (overflowExpanded)
            overflowExpanded = false;
    }
    onActiveChanged: {
        if (!active && overflowExpanded && !dragController.active)
            desktopCollapseTimer.restart();
    }

    Connections {
        target: typeof windowEffects !== "undefined" ? windowEffects : null
        function onDesktopClicked() {
            if (root.overflowExpanded
                    && !dragController.active
                    && !folderContextMenu.visible
                    && !root.iconContextMenuOpen
                    && !root.folderSettingsVisible)
                root.overflowExpanded = false;
        }
    }

    Connections {
        target: root.folderData
        function onItemsChanged() {
            root.overflowPreviewRevision++;
        }
    }

    Connections {
        target: dragController
        function onDragFinished(folderData, itemIndex, fromOverflow,
                                globalX, globalY) {
            if (folderData !== root.folderData)
                return;
            if (fromOverflow)
                root.finishOverflowDrag(itemIndex, globalX, globalY);
            else
                root.finishCompactDrag(itemIndex, globalX, globalY);
        }
    }

    Timer {
        id: desktopCollapseTimer
        interval: 140
        repeat: false
        onTriggered: {
            if (!root.active && root.overflowExpanded
                    && !dragController.active
                    && !folderContextMenu.visible
                    && !root.iconContextMenuOpen
                    && !root.folderSettingsVisible)
                root.overflowExpanded = false;
        }
    }

    onScreenChanged: Qt.callLater(clampToAvailableScreen)

    // ====== 外部文件拖放接收层(最底层, Qt 内部 OLE 翻译) ======
    DropArea {
        id: fileDropArea

        anchors.fill: parent
        z: 1000

        onEntered: function (drag) {
            if (drag.hasUrls)
                drag.acceptProposedAction();
        }

        onDropped: function (drop) {
            if (!root.folderData || !drop.hasUrls)
                return;

            for (let i = 0; i < drop.urls.length; i++) {
                root.folderData.addFile(drop.urls[i]);
            }
            drop.acceptProposedAction();
        }
    }

    // ====== 文件夹主体 ======
    Rectangle {
        id: folder

        z: 10
        x: 0
        y: 0
        width: root.baseWindowWidth
        height: root.baseWindowHeight

        radius: root.configuredCornerRadius

        color: {
            let configuredOpacity = root.folderData ? root.folderData.backgroundOpacity : 0.8;
            let effectiveOpacity = configuredOpacity;
            if (root.frostedGlassEnabled) {
                let glassTint = effectiveOpacity * 0.28;
                return root.lightTheme
                       ? Qt.rgba(1, 1, 1, glassTint)
                       : Qt.rgba(0.04, 0.04, 0.055, glassTint);
            }
            return root.folderData && root.folderData.backgroundStyle === "white"
                   ? Qt.rgba(1, 1, 1, effectiveOpacity)
                   : Qt.rgba(0.125, 0.125, 0.125, effectiveOpacity);
        }

        border.width: {
            if (root.currentBorderStyle === "none")
                return 0;
            return root.currentBorderStyle === "accent" ? 2 : 1;
        }

        border.color: {
            let opacity = root.folderData ? root.folderData.borderOpacity : 1.0;
            if (root.currentBorderStyle === "accent")
                return root.lightTheme ? Qt.rgba(0.36, 0.42, 1.0, 0.47 * opacity)
                                       : Qt.rgba(0.55, 0.60, 1.0, 0.63 * opacity);
            if (root.currentBorderStyle === "solid")
                return root.lightTheme ? Qt.rgba(0, 0, 0, 0.31 * opacity)
                                       : Qt.rgba(1, 1, 1, 0.44 * opacity);
            return root.lightTheme ? Qt.rgba(0, 0, 0, 0.15 * opacity)
                                   : Qt.rgba(1, 1, 1, 0.21 * opacity);
        }

        Behavior on radius { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: 180 } }
        Behavior on border.color { ColorAnimation { duration: 180 } }

        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            radius: Math.max(0, folder.radius - 1)
            color: "transparent"
            border.width: 1
            border.color: {
                let opacity = root.folderData ? root.folderData.borderOpacity : 1.0;
                return root.lightTheme ? Qt.rgba(1, 1, 1, 0.13 * opacity)
                                       : Qt.rgba(1, 1, 1, 0.09 * opacity);
            }
            visible: root.currentBorderStyle === "double"
        }


        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: folderContextMenu.popup()
        }

        // Declared behind the interactive children, so only a genuine click
        // on empty folder space collapses the expanded grid.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            enabled: root.hasOverflow && root.overflowExpanded
            onClicked: root.overflowExpanded = false
        }

        // ---- 标题栏 ----
        Row {
            x: root.layoutEdgePadding
            y: 12
            height: 30
            visible: root.showFolderHeader
            spacing: 10

            Rectangle {
                width: 7
                height: 7
                radius: 4
                color: root.lightTheme ? "#5B6CFF" : "#8D9AFF"
                anchors.verticalCenter: parent.verticalCenter
            }

            Text {
                text: root.folderName
                color: root.foregroundColor
                visible: root.showFolderHeader
                font.pixelSize: 18
                font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                width: Math.max(0, folder.width - root.layoutEdgePadding * 2 - 82)
            }

            Rectangle {
                width: countText.implicitWidth + 14
                height: 24
                radius: 12
                color: root.lightTheme ? "#10000000" : "#18ffffff"
                anchors.verticalCenter: parent.verticalCenter

                Text {
                    id: countText
                    anchors.centerIn: parent
                    text: root.folderData ? root.folderData.itemCount : 0
                    color: root.mutedColor
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }
            }

        }

        // ---- 图标区(可拖放排序) ----
        Item {
            x: root.layoutEdgePadding
            y: root.layoutHeaderHeight + root.layoutEdgePadding
            width: root.baseGridWidth
            height: root.baseGridHeight

            Repeater {
                // In overflow mode only the compact segment belongs to this
                // window. The expanded segment is instantiated on demand in
                // FolderOverflowPanel instead of remaining hidden here.
                model: !root.folderData ? 0
                       : root.overflowEnabled
                         ? Math.min(root.totalItems, root.compactVisibleCount)
                         : root.totalItems

                delegate: AppIcon {
                    item: {
                        root.overflowPreviewRevision;
                        return root.folderData
                                ? root.folderData.items.itemAt(index) : null;
                    }
                    iconSize: root.folderData ? root.folderData.iconSize : 64
                    cellSize: root.layoutCellSize
                    verticalCellSize: root.layoutVerticalCellSize
                    showName: root.folderData ? root.folderData.showIconNames : true
                    labelColor: root.folderData && root.folderData.backgroundStyle === "white"
                                ? "#202020" : "white"
                    lightTheme: root.lightTheme
                    showIconBorder: root.folderData ? root.folderData.showIconBorder : false
                    iconTone: root.folderData ? root.folderData.iconTone : "original"

                    itemIndex: index
                    indexedLayout: root.overflowEnabled
                    layoutIndex: root.overflowEnabled
                                 ? root.compactSlotForIndex(index)
                                 : index
                    layoutColumns: root.configuredColumns
                    layoutRows: root.configuredRows
                    horizontalLayout: false
                    draggable: true
                    globalDragTracking: root.overflowEnabled
                    globalDragActive: dragController.active
                                      && dragController.folderData === root.folderData
                                      && dragController.itemIndex === index
                    doubleClickToLaunch: root.folderData
                                         ? root.folderData.doubleClickToLaunch : false
                    onContextMenuOpenChanged: root.iconContextMenuOpen = contextMenuOpen

                    // 单击 / 右键菜单 → 打开文件
                    onOpenRequest: {
                        if (item) {
                            item.open();
                        }
                    }

                    // 右键菜单 → 打开文件位置
                    onOpenLocationRequest: function (path) {
                        folderData.openLocation(path);
                    }

                    // 右键菜单 → 删除
                    onRemoveRequest: function (index) {
                        folderData.removeFile(index);
                    }

                    onDragStarted: function(index) {
                        dragController.beginDrag(root.folderData, index, false);
                    }

                    // 拖拽排序: 交换位置或移动到空位
                    onRequestMove: function (index, x, y) {
                        if (!root.overflowEnabled)
                            folderData.moveItemToPosition(index, x, y);
                    }
                }
            }

            Rectangle {
                id: overflowCluster
                visible: root.hasOverflow
                x: (root.overflowClusterSlot % Math.max(1, root.configuredColumns))
                   * root.layoutCellSize
                y: Math.floor(root.overflowClusterSlot / Math.max(1, root.configuredColumns))
                   * root.layoutVerticalCellSize
                width: root.layoutIconSize
                height: root.layoutIconSize
                radius: Math.max(10, width * 0.22)
                color: clusterHover.hovered
                       ? (root.lightTheme ? "#22000000" : "#32ffffff")
                       : (root.lightTheme ? "#14000000" : "#22ffffff")
                border.width: 1
                border.color: root.lightTheme ? "#18000000" : "#28ffffff"
                z: 50

                Image {
                    id: overflowCoverSource
                    z: 5
                    readonly property string configuredSource: root.folderData ? root.folderData.overflowCover : ""
                    readonly property bool builtinCover: configuredSource.indexOf("assets/covers/") >= 0
                    anchors.fill: parent
                    anchors.margins: builtinCover ? root.layoutIconSize * 0.14 : 0
                    source: builtinCover && root.lightTheme
                            ? configuredSource.replace(".svg", "-light.svg")
                            : configuredSource
                    visible: source.toString() !== ""
                    fillMode: Image.PreserveAspectCrop
                    smooth: true
                    mipmap: true
                    clip: true
                }

                Repeater {
                    model: Math.min(4, Math.max(0, root.totalItems - root.compactVisibleCount))
                    Item {
                        required property int index
                        visible: !root.folderData || root.folderData.overflowCover === ""
                        opacity: root.overflowPreviewOpacity
                        readonly property var overflowItem: {
                            root.overflowPreviewRevision;
                            return root.folderData
                                    ? root.folderData.items.itemAt(root.compactVisibleCount + index)
                                    : null;
                        }
                        width: overflowCluster.width * 0.31
                        height: width
                        x: overflowCluster.width * (index % 2 === 0 ? 0.16 : 0.53)
                        y: overflowCluster.height * (index < 2 ? 0.16 : 0.53)
                        Image {
                            id: overflowSourceIcon
                            anchors.fill: parent
                            source: parent.overflowItem ? parent.overflowItem.icon : ""
                            asynchronous: true
                            sourceSize.width: Math.min(64, Math.max(32, parent.width * 2))
                            sourceSize.height: Math.min(64, Math.max(32, parent.height * 2))
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                            mipmap: true
                            visible: !root.folderData
                                     || root.folderData.iconTone !== "grayscale"
                        }
                        MultiEffect {
                            anchors.fill: overflowSourceIcon
                            source: overflowSourceIcon
                            visible: root.folderData && root.folderData.iconTone === "grayscale"
                            saturation: -1
                        }
                    }
                }

                HoverHandler { id: clusterHover }
                TapHandler { onTapped: root.overflowExpanded = !root.overflowExpanded }
                Behavior on color { ColorAnimation { duration: 130 } }
                scale: clusterHover.hovered ? 1.05 : 1
                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            }
        }
    }

    // A separate native window owns the overflow grid. Expanding it never
    // changes this folder window's geometry or delegate layout.
    FolderOverflowWindow {
        id: overflowPanel
        x: root.visualExpansionDirection === "left"
           ? root.x - root.overflowPanelGap - width
           : root.visualExpansionDirection === "right"
             ? root.x + root.width + root.overflowPanelGap
             : root.x
        y: root.visualExpansionDirection === "up"
           ? root.y - root.overflowPanelGap - height
           : root.visualExpansionDirection === "down"
             ? root.y + root.height + root.overflowPanelGap
             : root.y + root.layoutHeaderHeight

        folderData: root.folderData
        expansionDirection: root.visualExpansionDirection
        startIndex: root.compactVisibleCount
        totalItems: root.totalItems
        itemsRevision: root.overflowPreviewRevision
        baseColumns: root.configuredColumns
        baseRows: root.configuredRows
        iconSize: root.layoutIconSize
        cellSize: root.layoutCellSize
        verticalCellSize: root.layoutVerticalCellSize
        edgePadding: root.layoutEdgePadding
        expanded: root.overflowExpanded
        visualExpanded: root.overflowVisualExpanded
        sharedTransitionActive: root.overflowTransitionActive
        sharedTransitionCount: root.folderData
                               && root.folderData.overflowCover === ""
                               ? root.transitionIconCount : 0
        showIconNames: root.showIconLabels
        showIconBorder: root.folderData ? root.folderData.showIconBorder : false
        doubleClickToLaunch: root.folderData
                             ? root.folderData.doubleClickToLaunch : false
        iconTone: root.folderData ? root.folderData.iconTone : "original"
        labelColor: root.folderData && root.folderData.backgroundStyle === "white"
                    ? "#202020" : "white"
        lightTheme: root.lightTheme
        frostedGlassEnabled: root.frostedGlassEnabled
        surfaceColor: folder.color
        surfaceRadius: folder.radius
        surfaceBorderWidth: folder.border.width
        surfaceBorderColor: folder.border.color
        showInnerBorder: root.currentBorderStyle === "double"
        innerBorderColor: {
            let opacity = root.folderData ? root.folderData.borderOpacity : 1.0;
            return root.lightTheme ? Qt.rgba(1, 1, 1, 0.13 * opacity)
                                   : Qt.rgba(1, 1, 1, 0.09 * opacity);
        }

        onCollapseRequested: root.overflowExpanded = false
        onContextMenuStateChanged: function(open) {
            root.iconContextMenuOpen = open;
        }
        onIconDragStarted: function(globalIndex) {
            dragController.beginDrag(root.folderData, globalIndex, true);
        }
    }

    FolderOverflowTransitionWindow {
        id: overflowTransition
        // A transient native child is guaranteed to remain above the overflow
        // panel while its icon copies cross onto that panel.
        transientParent: overflowPanel
        folderData: root.folderData
        startIndex: root.compactVisibleCount
        itemsRevision: root.overflowPreviewRevision
        onSourceHandoffReady: function(expanding) {
            if (expanding)
                root.overflowPreviewOpacity = 0;
        }
        onHandoffReady: function(expanded) {
            if (!expanded)
                root.overflowPreviewOpacity = 1;
            root.overflowTransitionActive = false;
        }
    }

    // Floating drag preview that follows the cursor smoothly across the main
    // folder window, the inter-panel gap, and the overflow window.
    Window {
        id: dragGhostWindow
        readonly property bool showing: dragController.active
                                        && dragController.folderData === root.folderData
                                        && dragController.itemIndex >= 0
        readonly property var draggedItem: showing && root.folderData
                                           ? root.folderData.items.itemAt(dragController.itemIndex)
                                           : null
        visible: showing && draggedItem !== null
        width: Math.round(root.layoutIconSize * 1.15)
        height: width
        x: Math.round(dragController.globalX - width / 2)
        y: Math.round(dragController.globalY - height / 2)
        color: "transparent"
        opacity: 0.9
        flags: Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint
               | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
               | Qt.WindowStaysOnTopHint

        Image {
            anchors.centerIn: parent
            width: root.layoutIconSize
            height: root.layoutIconSize
            source: dragGhostWindow.draggedItem ? dragGhostWindow.draggedItem.icon : ""
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
            sourceSize.width: Math.min(192, Math.max(64, width * 2))
            sourceSize.height: Math.min(192, Math.max(64, height * 2))
        }
    }

    // ====== 窗口拖动条(顶部) ======
    MouseArea {
        id: dragArea
        z: 1001
        enabled: !root.folderData || !root.folderData.lockPosition

        x: folder.x
        y: folder.y
        width: folder.width

        height: root.showFolderHeader ? 46 : Math.min(16, root.layoutEdgePadding)

        onPressed: function (mouse) {
            root.startSystemMove();
        }

        onReleased: function (mouse) {
            // 松手时立即写盘, 防止 onClosing 未触发导致位置丢失
            if (root.folderData) {
                root.folderData.setWindowPosition(root.x, root.y);
            }
            if (typeof folderManager !== 'undefined') {
                folderManager.save();
            }
        }
    }

    // ====== 延迟恢复+显示: 先设位置再 visible=true, 消除位置竞态 ======
    Timer {
        id: restoreTimer

        interval: 0
        repeat: false

        onTriggered: {
            root.width = root.targetWindowWidth;
            root.height = root.targetWindowHeight;
            root.geometryReady = true;
            if (root.folderData &&
                root.folderData.windowX >= 0 &&
                root.folderData.windowY >= 0)
            {
                root.x = root.folderData.windowX;
                root.y = root.folderData.windowY;

            }

            // 最终显示窗口(位置已确定, 不会闪烁)
            root.visible = true;
            windowEnterAnimation.start();
            Qt.callLater(root.applyWindowEffects);
            Qt.callLater(root.clampToAvailableScreen);
            Qt.callLater(function() {
                if (typeof windowEffects !== "undefined")
                    windowEffects.sendToDesktopLayer(root);
            });
            Qt.callLater(function() {
                if (!root.nativeDropRegistered && root.folderData) {
                    dropHandler.registerWindowTarget(root, root.folderData, "addFile");
                    root.nativeDropRegistered = true;
                }
            });
        }
    }

    Component.onCompleted: {
        restoreTimer.start();
    }

    // ====== 关闭时持久化窗口位置 ======
    onClosing: function () {
        dragController.cancelDrag(root.folderData);
        if (root.folderData) {
            root.folderData.setWindowPosition(root.x + folder.x,
                                              root.y + folder.y);
        }
        if (typeof folderManager !== 'undefined') {
            folderManager.save();
        }
        if (root.nativeDropRegistered) {
            dropHandler.unregisterWindowTarget(root);
            root.nativeDropRegistered = false;
        }
        if (typeof windowEffects !== "undefined")
            windowEffects.applyFrostedGlass(root, false, root.lightTheme, false, -1);
    }
}
