import QtQuick
import QtQuick.Window

Window {
    id: root

    property var folderData
    property int startIndex: 0
    property int itemsRevision: 0
    property var originRects: []
    property var targetRects: []
    property bool expanding: true
    property real progress: 0

    signal sourceHandoffReady(bool expanding)
    signal handoffReady(bool expanded)

    color: "transparent"
    visible: false
    flags: Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint
           | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput

    function play(expand, origins, targets) {
        if (!folderData || origins.length === 0
                || origins.length !== targets.length)
            return;

        let minX = origins[0].x;
        let minY = origins[0].y;
        let maxX = origins[0].x + origins[0].width;
        let maxY = origins[0].y + origins[0].height;
        for (let i = 0; i < origins.length; ++i) {
            minX = Math.min(minX, origins[i].x, targets[i].x);
            minY = Math.min(minY, origins[i].y, targets[i].y);
            maxX = Math.max(maxX, origins[i].x + origins[i].width,
                            targets[i].x + targets[i].width);
            maxY = Math.max(maxY, origins[i].y + origins[i].height,
                            targets[i].y + targets[i].height);
        }

        root.x = Math.floor(minX) - 2;
        root.y = Math.floor(minY) - 2;
        root.width = Math.max(1, Math.ceil(maxX - minX) + 4);
        root.height = Math.max(1, Math.ceil(maxY - minY) + 4);
        root.originRects = origins;
        root.targetRects = targets;
        root.expanding = expand;
        root.progress = expand ? 0 : 1;
        handoffTimer.stop();
        startTimer.stop();
        root.visible = true;
        transitionAnimation.stop();
        travelAnimation.from = root.progress;
        travelAnimation.to = expand ? 1.01 : -0.01;
        reboundAnimation.from = travelAnimation.to;
        reboundAnimation.to = expand ? 1 : 0;
        // Keep the copy stationary for one rendered frame. This lets the
        // compact preview hand off to an identical pixel position without a
        // frame where both copies are visibly moving or neither copy exists.
        startTimer.restart();

        if (typeof windowEffects !== "undefined")
            Qt.callLater(function() { windowEffects.raiseInDesktopLayer(root); });
    }

    Repeater {
        model: Math.min(root.originRects.length, root.targetRects.length)

        delegate: Item {
            required property int index
            readonly property var sourceRect: root.originRects[index]
            readonly property var destinationRect: root.targetRects[index]
            readonly property var overflowItem: {
                root.itemsRevision;
                return root.folderData
                        ? root.folderData.items.itemAt(root.startIndex + index)
                        : null;
            }

            x: sourceRect.x - root.x
               + (destinationRect.x - sourceRect.x) * root.progress
            y: sourceRect.y - root.y
               + (destinationRect.y - sourceRect.y) * root.progress
            width: sourceRect.width
                   + (destinationRect.width - sourceRect.width) * root.progress
            height: sourceRect.height
                    + (destinationRect.height - sourceRect.height) * root.progress
            opacity: index < 4 ? 1 : Math.min(1, Math.max(0, root.progress * 3))

            Image {
                anchors.fill: parent
                source: parent.overflowItem ? parent.overflowItem.icon : ""
                // Keep sourceSize fixed to the target size instead of the
                // animating width/height so Qt does not re-decode PNGs every frame.
                sourceSize.width: Math.min(128, Math.max(64, Math.round(parent.destinationRect.width * 2)))
                sourceSize.height: Math.min(128, Math.max(64, Math.round(parent.destinationRect.height * 2)))
                fillMode: Image.PreserveAspectFit
                smooth: true
                mipmap: true
            }
        }
    }

    Timer {
        id: startTimer
        interval: 16
        repeat: false
        onTriggered: {
            // The overflow panel applies its native desktop-layer effects
            // asynchronously when it first becomes visible. Reassert the
            // transition window's order afterwards, before hiding the source
            // thumbnails, so the moving copies stay above the panel surface.
            if (typeof windowEffects !== "undefined")
                windowEffects.raiseInDesktopLayer(root);
            root.sourceHandoffReady(root.expanding);
            transitionAnimation.start();
        }
    }

    SequentialAnimation {
        id: transitionAnimation

        NumberAnimation {
            id: travelAnimation
            target: root
            property: "progress"
            duration: 245
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            id: reboundAnimation
            target: root
            property: "progress"
            duration: 110
            // Give the short return enough time to read as a real rebound. The
            // horizontal tangent at the end makes the icon settle continuously
            // instead of appearing to have its motion cut off at the target.
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.20, 0.68, 0.30, 1.0, 1.0, 1.0]
        }
        onFinished: {
            root.handoffReady(root.expanding);
            handoffTimer.restart();
        }
    }

    Timer {
        id: handoffTimer
        interval: 16
        repeat: false
        onTriggered: root.visible = false
    }
}
