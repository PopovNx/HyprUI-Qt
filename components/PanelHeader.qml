import QtQuick
import qs.services

Item {
    id: root

    property string icon: ""
    property color iconColor: Theme.blue
    property string title: ""
    property string subtitle: ""
    default property alias trailing: controls.data

    implicitHeight: 30 + 10 + 1

    Item {
        id: iconBox
        width: 30
        height: 30

        StyledText {
            anchors.centerIn: parent
            text: root.icon
            font.pixelSize: 22
            color: root.iconColor
        }
    }

    Column {
        anchors.left: iconBox.right
        anchors.leftMargin: 10
        anchors.right: controls.left
        anchors.rightMargin: 10
        anchors.verticalCenter: iconBox.verticalCenter
        spacing: 1

        StyledText {
            width: parent.width
            text: root.title
            elide: Text.ElideRight
            font.pixelSize: 14
            font.bold: true
            font.letterSpacing: 0.5
            color: Theme.fg
        }

        StyledText {
            width: parent.width
            visible: text.length > 0
            text: root.subtitle.toUpperCase()
            elide: Text.ElideRight
            font.pixelSize: 11
            font.letterSpacing: 0.9
            color: Theme.fgDim
        }
    }

    Row {
        id: controls
        anchors.right: parent.right
        anchors.verticalCenter: iconBox.verticalCenter
        spacing: 6
    }

    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: 1
        color: Theme.divider
    }
}
