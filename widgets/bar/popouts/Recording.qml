import QtQuick
import Quickshell.Widgets
import qs.components
import qs.services

PopoutPage {
    id: root

    implicitWidth: 280
    implicitHeight: content.implicitHeight + 20

    Column {
        id: content
        x: 10
        y: 10
        width: parent.width - 20
        spacing: 6

        StyledText {
            text: "Privacy"
            font.pixelSize: 13
            font.bold: true
        }

        StyledText {
            visible: !RecordingService.active
            text: "Nothing is recording"
            color: Theme.fgDim
        }

        Repeater {
            model: RecordingService.apps

            StyledRect {
                id: row

                required property var modelData

                width: content.width
                height: 34
                radius: 8
                color: Theme.layer

                IconImage {
                    id: icon
                    anchors.left: parent.left
                    anchors.leftMargin: 9
                    anchors.verticalCenter: parent.verticalCenter
                    implicitSize: 18
                    source: row.modelData.icon
                    visible: source != "" && status === Image.Ready
                }

                StyledText {
                    anchors.centerIn: icon
                    visible: !icon.visible
                    text: "󰣆"
                    font.pixelSize: 14
                    color: Theme.purple
                }

                StyledText {
                    anchors.left: icon.right
                    anchors.leftMargin: 9
                    anchors.right: kinds.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.modelData.name
                    elide: Text.ElideRight
                }

                Row {
                    id: kinds
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    Kind { shown: row.modelData.mic; text: "󰍬"; color: Theme.pink }
                    Kind { shown: row.modelData.camera; text: "󰄀"; color: Theme.purple }
                    Kind { shown: row.modelData.screen; text: "󰹑"; color: Theme.blue }
                }
            }
        }
    }

    component Kind: StyledText {
        property bool shown
        visible: shown
        font.pixelSize: 14
    }
}
