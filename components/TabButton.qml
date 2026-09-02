import QtQuick
import qs.services

StyledRect {
    id: tab

    property string icon
    property string text
    property bool selected
    signal clicked

    implicitHeight: 30
    radius: 8
    color: selected ? Theme.accentFill : Theme.layer
    border.width: 1
    border.color: selected ? Theme.accentOutline : "transparent"

    Row {
        anchors.centerIn: parent
        spacing: 6

        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: tab.icon
            font.pixelSize: 13
            color: tab.selected ? Theme.blue : Theme.fgDim
        }

        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: tab.text
            font.pixelSize: 11
            font.bold: true
            color: tab.selected ? Theme.fg : Theme.fgDim
        }
    }

    StateLayer {
        onClicked: tab.clicked()
    }
}
