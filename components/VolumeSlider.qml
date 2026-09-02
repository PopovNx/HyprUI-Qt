import QtQuick
import qs.services

Item {
    id: root

    property real value: 0
    property bool muted: false
    property color accent: Theme.blue

    signal moved(real value)

    readonly property bool active: mouse.containsMouse || mouse.pressed
    readonly property real shown: Math.max(0, Math.min(1, mouse.pressed ? mouse.dragValue : value))

    implicitHeight: 18

    Rectangle {
        id: track
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: root.active ? 6 : 4
        radius: height / 2
        color: Theme.layer

        Behavior on height { Anim { duration: Theme.anim.fast } }

        Rectangle {
            width: Math.max(height, parent.width * root.shown)
            height: parent.height
            radius: parent.radius
            color: root.muted ? Theme.alpha(Theme.fgDim, 0.5) : root.accent

            Behavior on color { CAnim {} }
        }
    }

    Rectangle {
        x: Math.round(track.width * root.shown - width / 2)
        anchors.verticalCenter: parent.verticalCenter
        width: root.active ? 14 : 0
        height: width
        radius: width / 2
        color: Theme.fg
        border.width: 3
        border.color: root.muted ? Theme.fgDim : root.accent

        Behavior on width { Anim { duration: Theme.anim.fast } }
    }

    MouseArea {
        id: mouse

        property real dragValue: 0

        anchors.fill: parent
        anchors.topMargin: -4
        anchors.bottomMargin: -4
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        preventStealing: true

        function valueAt(x: real): real {
            return Math.max(0, Math.min(1, x / width));
        }

        onPressed: event => {
            dragValue = valueAt(event.x);
            root.moved(dragValue);
        }
        onPositionChanged: event => {
            if (pressed) {
                dragValue = valueAt(event.x);
                root.moved(dragValue);
            }
        }
        onWheel: event => {
            const step = event.angleDelta.y > 0 ? 0.05 : -0.05;
            root.moved(Math.max(0, Math.min(1, Math.round((root.value + step) * 20) / 20)));
        }
    }
}
