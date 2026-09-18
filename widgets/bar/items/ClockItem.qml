import QtQuick
import Quickshell
import qs.components
import qs.services

StyledRect {
    id: root

    visible: Config.shows("clock", true)
    implicitWidth: row.implicitWidth + 22
    implicitHeight: 26
    radius: Theme.pillRadius

    SystemClock {
        id: clock
        precision: SystemClock.Seconds
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 9

        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: Qt.formatDate(clock.date, "ddd yyyy-MM-dd")
            font.pixelSize: 14
            color: Theme.fgDim
        }

        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: Qt.formatTime(clock.date, "hh:mm:ss")
            font.pixelSize: 14
            font.bold: true
            font.features: { "tnum": 1 }
        }
    }

    StateLayer {
        onClicked: BarService.toggle("clock", root)
    }
}
