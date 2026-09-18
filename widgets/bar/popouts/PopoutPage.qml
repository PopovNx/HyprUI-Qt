import QtQuick
import qs.components
import qs.services

Item {
    property bool current: false

    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? parent.height - height : 0
    width: implicitWidth
    height: implicitHeight
    opacity: current ? 1 : 0
    visible: opacity > 0

    Behavior on opacity { Anim { duration: Theme.anim.fast } }
}
