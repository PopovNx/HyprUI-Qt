import QtQuick
import qs.services

StyledRect {
    id: root

    property string text: ""
    property bool active: false
    property bool interactive: true

    signal clicked

    implicitWidth: label.implicitWidth + 28
    implicitHeight: label.implicitHeight + 8
    radius: height / 2
    color: active ? Theme.accentFill : Theme.layer
    border.width: 1
    border.color: active ? Theme.accentOutline : Theme.outline

    StyledText {
        id: label
        anchors.centerIn: parent
        text: root.text.toUpperCase()
        font.pixelSize: 11
        font.bold: true
        font.letterSpacing: 0.9
        color: root.active ? Theme.blue : Theme.fgDim
    }

    StateLayer {
        tint: Theme.purple
        disabled: !root.interactive
        onClicked: root.clicked()
    }
}
