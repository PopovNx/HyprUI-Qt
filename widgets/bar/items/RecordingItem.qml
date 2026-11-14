import QtQuick
import qs.components
import qs.services

StyledRect {
    id: root

    visible: RecordingService.active
    implicitWidth: row.implicitWidth + 16
    implicitHeight: 24
    radius: Theme.pillRadius

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 10

        Indicator { count: RecordingService.micCount; icon: "󰍬"; color: Theme.pink }
        Indicator { count: RecordingService.cameraCount; icon: "󰄀"; color: Theme.purple }
        Indicator { count: RecordingService.screenCount; icon: "󰹑"; color: Theme.blue }
    }

    StateLayer {
        onClicked: BarService.toggle("rec", root)
    }

    component Indicator: Row {
        property int count
        property string icon
        property color color

        visible: count > 0
        spacing: 5

        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: parent.icon
            font.pixelSize: 14
            color: parent.color
        }

        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: parent.count
            font.pixelSize: 12
            font.bold: true
        }
    }
}
