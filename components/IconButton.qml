import QtQuick
import qs.services

StyledRect {
    id: root

    property string icon: ""
    property int iconSize: 14
    property color iconColor: Theme.fg
    property color bgNormal: Theme.layer

    signal clicked

    implicitWidth: 28
    implicitHeight: 28
    radius: width / 2
    color: bgNormal
    opacity: enabled ? 1 : 0.4

    StyledText {
        anchors.centerIn: parent
        text: root.icon
        font.pixelSize: root.iconSize
        color: root.iconColor
    }

    StateLayer {
        onClicked: root.clicked()
    }
}
