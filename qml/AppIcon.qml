import QtQuick
import QtQuick.Controls
import QtQuick.Effects

Item {
    id: appIcon

    property int iconSize: 64
    property int cellSize: 100
    property int verticalCellSize: cellSize

    width: iconSize
    height: showName ? iconSize + Math.min(24, Math.max(0, verticalCellSize - iconSize)) : iconSize

    property var item
    property int itemIndex: -1
    property bool showName: true
    property color labelColor: "white"
    property bool lightTheme: false
    property bool showIconBorder: false
    property string iconTone: "original"
    property bool indexedLayout: false
    property int layoutIndex: itemIndex
    property int layoutColumns: 1
    property int layoutRows: 1
    property bool horizontalLayout: false
    property real layoutOffsetX: 0
    property real layoutOffsetY: 0
    property bool draggable: true
    property bool globalDragTracking: false
    property bool globalDragActive: false
    property bool doubleClickToLaunch: false
    property bool animateEntry: true
    property real layoutOpacity: 1.0
    property bool animateLayoutOpacity: true
    readonly property bool contextMenuOpen: contextMenu.visible
    property real entryScale: animateEntry ? 0.88 : 1.0
    property real entryOpacity: animateEntry ? 0.0 : 1.0

    // 信号: 由 FolderWindow 处理
    signal requestMove(int index, int x, int y)
    signal dragStarted(int index)
    signal openRequest()
    signal openLocationRequest(string path)
    signal removeRequest(int index)

    function restoreLayoutBindings() {
        // drag.target replaces the original x/y bindings. Restore them after
        // both a normal release and a cross-window cancellation.
        appIcon.x = Qt.binding(function() {
            if (!appIcon.indexedLayout)
                return appIcon.item ? appIcon.item.x : 0;
            return (appIcon.horizontalLayout
                    ? Math.floor(appIcon.layoutIndex / Math.max(1, appIcon.layoutRows)) * appIcon.cellSize
                    : (appIcon.layoutIndex % Math.max(1, appIcon.layoutColumns)) * appIcon.cellSize)
                    + appIcon.layoutOffsetX;
        });
        appIcon.y = Qt.binding(function() {
            if (!appIcon.indexedLayout)
                return appIcon.item ? appIcon.item.y : 0;
            return (appIcon.horizontalLayout
                    ? (appIcon.layoutIndex % Math.max(1, appIcon.layoutRows)) * appIcon.verticalCellSize
                    : Math.floor(appIcon.layoutIndex / Math.max(1, appIcon.layoutColumns)) * appIcon.verticalCellSize)
                    + appIcon.layoutOffsetY;
        });
    }

    x: indexedLayout ? (horizontalLayout
                        ? Math.floor(layoutIndex / Math.max(1, layoutRows)) * cellSize
                        : (layoutIndex % Math.max(1, layoutColumns)) * cellSize) + layoutOffsetX
                     : (item ? item.x : 0)
    y: indexedLayout ? (horizontalLayout
                        ? (layoutIndex % Math.max(1, layoutRows)) * verticalCellSize
                        : Math.floor(layoutIndex / Math.max(1, layoutColumns)) * verticalCellSize) + layoutOffsetY
                     : (item ? item.y : 0)

    opacity: entryOpacity * layoutOpacity

    Component.onCompleted: {
        if (animateEntry)
            enterAnimation.start();
    }

    ParallelAnimation {
        id: enterAnimation
        NumberAnimation { target: appIcon; property: "entryOpacity"; to: 1; duration: 220; easing.type: Easing.OutCubic }
        NumberAnimation { target: appIcon; property: "entryScale"; to: 1; duration: 260; easing.type: Easing.OutBack }
    }

    Behavior on layoutOpacity {
        enabled: appIcon.animateLayoutOpacity
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }

    // 拖动时置于顶层
    z: dragArea.drag.active ? 999 : 0

    Rectangle {
        anchors.fill: parent
        anchors.margins: -6
        radius: 14
        color: dragArea.drag.active
               ? (appIcon.lightTheme ? "#28000000" : "#35ffffff")
               : dragArea.containsMouse
                 ? (appIcon.lightTheme ? "#14000000" : "#20ffffff")
                 : "transparent"
        border.width: dragArea.drag.active ? 1 : 0
        border.color: appIcon.lightTheme ? "#30000000" : "#45ffffff"
        Behavior on color { ColorAnimation { duration: 130 } }
        Behavior on border.width { NumberAnimation { duration: 100 } }
    }

    Item {
        width: appIcon.iconSize
        height: appIcon.iconSize

        // 拖动时半透明
        opacity: appIcon.globalDragActive ? 0.25 : (dragArea.drag.active ? 0.82 : 1.0)
        Behavior on opacity {
            NumberAnimation { duration: 150 }
        }

        Rectangle {
            anchors.fill: parent
            radius: Math.max(10, width * 0.22)
            visible: appIcon.showIconBorder
            color: appIcon.lightTheme ? "#0d000000" : "#10ffffff"
            border.width: Math.max(1, appIcon.iconSize / 48)
            border.color: appIcon.lightTheme ? "#3d000000" : "#52ffffff"
            Behavior on color { ColorAnimation { duration: 140 } }
        }

        Image {
            id: sourceIcon
            anchors.fill: parent
            anchors.margins: appIcon.showIconBorder
                             ? Math.max(6, appIcon.iconSize * 0.13)
                             : Math.max(2, appIcon.iconSize * 0.04)
            source: item ? item.icon : ""
            asynchronous: true
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
            sourceSize.width: Math.min(192, Math.max(64, appIcon.iconSize * 2))
            sourceSize.height: Math.min(192, Math.max(64, appIcon.iconSize * 2))
            visible: appIcon.iconTone !== "grayscale"
        }

        Loader {
            anchors.fill: sourceIcon
            active: appIcon.iconTone === "grayscale"
            sourceComponent: Component {
                MultiEffect {
                    source: sourceIcon
                    saturation: -1
                }
            }
        }

    }

    Text {
        y: appIcon.iconSize + 4
        width: appIcon.width
        text: item ? item.name : ""
        color: appIcon.labelColor
        visible: appIcon.showName
        font.pixelSize: 12
        font.weight: dragArea.containsMouse ? Font.DemiBold : Font.Normal
        elide: Text.ElideRight
        maximumLineCount: 1
        horizontalAlignment: Text.AlignHCenter
        opacity: dragArea.containsMouse ? 1.0 : 0.88
        Behavior on opacity { NumberAnimation { duration: 120 } }
    }

    // 右键菜单
    Menu {
        id: contextMenu
        popupType: Popup.Window

        MenuItem {
            text: "打开"
            onTriggered: {
                appIcon.openRequest();
            }
        }

        MenuItem {
            text: "打开文件位置"
            onTriggered: {
                if (appIcon.item) {
                    appIcon.openLocationRequest(appIcon.item.path);
                }
            }
        }

        MenuSeparator {}

        MenuItem {
            text: "删除"
            onTriggered: {
                appIcon.removeRequest(appIcon.itemIndex);
            }
        }
    }

    MouseArea {
        id: dragArea
        anchors.fill: parent
        hoverEnabled: true
        drag.target: (appIcon.draggable && !appIcon.globalDragTracking) ? appIcon : null
        drag.minimumX: 0
        drag.minimumY: 0
        drag.maximumX: Math.max(0, appIcon.parent.width - appIcon.width)
        drag.maximumY: Math.max(0, appIcon.parent.height - appIcon.height)

        acceptedButtons: Qt.LeftButton | Qt.RightButton

        // 区分点击与拖拽
        property point pressScenePosition
        property bool wasDragged: false
        property bool dragSessionStarted: false

        onPressed: function (mouse) {
            // 右键按下 → 立即弹出菜单(标准右键行为)
            if (mouse.button === Qt.RightButton) {
                contextMenu.popup(mouse.x, mouse.y);
                return;
            }

            // 左键按下 → 记录起点用于拖拽判断
            pressScenePosition = appIcon.mapToItem(null, mouse.x, mouse.y);
            wasDragged = false;
            dragSessionStarted = false;
        }

        onPositionChanged: function(mouse) {
            // hoverEnabled is true; ignore plain hover movement when left
            // button is not held down.
            if (!(mouse.buttons & Qt.LeftButton))
                return;
            let p = appIcon.mapToItem(null, mouse.x, mouse.y);
            if (Math.abs(p.x - pressScenePosition.x) >= 5 ||
                    Math.abs(p.y - pressScenePosition.y) >= 5) {
                wasDragged = true;
                if (appIcon.globalDragTracking && !dragSessionStarted) {
                    dragSessionStarted = true;
                    appIcon.dragStarted(appIcon.itemIndex);
                }
            }
        }

        onReleased: function (mouse) {
            // 仅处理左键释放
            if (mouse.button !== Qt.LeftButton)
                return;

            if (!wasDragged) {
                if (!appIcon.doubleClickToLaunch)
                    appIcon.openRequest();
                return;
            }

            if (!appIcon.draggable)
                return;

            // Overflow mode is completed by DragController, which observes
            // the real system button state even if another native window
            // cancels this MouseArea's grab.
            if (appIcon.globalDragTracking) {
                dragSessionStarted = false;
                return;
            }

            // ---- 拖拽结束: 吸附网格 & 触发排序 ----
            let gridSize = appIcon.cellSize;
            let nx = Math.max(0, Math.min(Math.round(appIcon.x / gridSize) * gridSize,
                                          appIcon.parent.width - appIcon.width));
            let ny = Math.max(0, Math.min(Math.round(appIcon.y / appIcon.verticalCellSize) * appIcon.verticalCellSize,
                                          appIcon.parent.height - appIcon.height));

            // 先更新 model
            appIcon.requestMove(appIcon.itemIndex, nx, ny);

            appIcon.restoreLayoutBindings();
        }

        onCanceled: {
            if (dragSessionStarted && !appIcon.globalDragTracking)
                appIcon.restoreLayoutBindings();
            dragSessionStarted = false;
        }

        onDoubleClicked: function(mouse) {
            if (mouse.button === Qt.LeftButton && appIcon.doubleClickToLaunch
                    && !wasDragged)
                appIcon.openRequest();
        }
    }

    // 悬停放大 / 拖拽放大
    scale: entryScale * (dragArea.drag.active ? 1.10
                         : (dragArea.pressed && (dragArea.pressedButtons & Qt.LeftButton)) ? 0.96
                         : (dragArea.containsMouse || contextMenu.visible) ? 1.04 : 1.0)
    Behavior on scale {
        NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
    }
}
