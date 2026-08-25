import QtQuick
import qs.services

MouseArea {
    id: root

    property color tint: Theme.fg
    property bool disabled: false

    anchors.fill: parent
    enabled: !disabled
    hoverEnabled: true
    cursorShape: disabled ? Qt.ArrowCursor : Qt.PointingHandCursor

    Rectangle {
        anchors.fill: parent
        radius: root.parent?.radius ?? 0
        color: root.tint
        opacity: root.disabled ? 0 : root.pressed ? 0.12 : root.containsMouse ? 0.06 : 0

        Behavior on opacity { Anim { duration: Theme.anim.fast } }
    }
}
