import QtQuick
import qs.services

Item {
    id: meter

    property string label: ""
    property string value: ""
    property real fraction: 0
    property real marker: -1
    property color accent: Theme.blue

    implicitHeight: 26

    StyledText {
        anchors.left: parent.left
        anchors.right: valueText.left
        anchors.rightMargin: 8
        text: meter.label
        elide: Text.ElideRight
        font.pixelSize: 10
        font.bold: true
        font.letterSpacing: 0.6
        color: Theme.fgDim
    }

    StyledText {
        id: valueText
        anchors.right: parent.right
        text: meter.value
        font.pixelSize: 10
        color: Theme.fg
    }

    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: 4
        radius: 2
        color: Theme.layer

        Rectangle {
            width: parent.width * Math.max(0, Math.min(1, meter.fraction))
            height: parent.height
            radius: 2
            color: meter.accent

            Behavior on width { Anim {} }
            Behavior on color { CAnim {} }
        }

        Rectangle {
            visible: meter.marker > 0 && meter.marker < 1
            x: parent.width * meter.marker - 1
            y: -2
            width: 2
            height: parent.height + 4
            radius: 1
            color: Theme.fg
            opacity: 0.75
        }
    }
}
