import QtQuick
import qs.services

StyledRect {
    id: root

    property string text: ""
    property bool isConnected: false
    property bool busy: false

    signal clicked

    readonly property color accent: isConnected ? Theme.pink : Theme.purple

    implicitWidth: Math.max(label.implicitWidth + 20, 112)
    implicitHeight: label.implicitHeight + 8
    radius: 8
    opacity: busy ? 0.6 : 1
    color: Theme.layer
    border.width: 1
    border.color: Theme.alpha(accent, state.containsMouse ? (isConnected ? 0.6 : 0.45) : (isConnected ? 0.38 : 0.24))

    Behavior on opacity { Anim { duration: Theme.anim.fast } }

    StyledText {
        id: label
        anchors.centerIn: parent
        text: root.text.toUpperCase()
        font.pixelSize: 11
        font.bold: true
        font.letterSpacing: 0.5
    }

    StateLayer {
        id: state
        tint: root.accent
        disabled: root.busy
        onClicked: root.clicked()
    }
}
