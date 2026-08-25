import QtQuick
import qs.services

StyledRect {
    id: root

    property string icon: ""
    property string value: ""
    property color iconColor: Theme.fgDim
    property color valueColor: Theme.fg
    property int iconSize: 11
    property int valueSize: 11
    property bool clickable: false

    signal clicked

    implicitWidth: row.implicitWidth + 16
    implicitHeight: 24
    radius: Theme.pillRadius

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6

        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: root.icon
            font.pixelSize: root.iconSize
            color: root.iconColor
        }

        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            visible: text.length > 0
            text: root.value
            font.pixelSize: root.valueSize
            font.bold: true
            color: root.valueColor
        }
    }

    StateLayer {
        disabled: !root.clickable
        onClicked: root.clicked()
    }
}
