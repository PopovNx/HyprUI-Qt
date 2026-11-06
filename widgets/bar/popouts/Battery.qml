import QtQuick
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
        spacing: 8

        StyledText {
            text: "Battery"
            font.pixelSize: 13
            font.bold: true
        }

        Row {
            spacing: 10

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: BatteryService.icon
                font.pixelSize: 20
                color: BatteryService.charging || BatteryService.onAc ? Theme.blue : Theme.purple
            }

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: `${BatteryService.percent}%`
                font.pixelSize: 18
                font.bold: true
            }

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: BatteryService.stateText
                color: Theme.fgDim
            }
        }

        StyledRect {
            width: content.width
            height: 8
            radius: 4
            color: Theme.layer

            StyledRect {
                width: parent.width * Math.min(1, BatteryService.percent / 100)
                height: parent.height
                radius: parent.radius
                color: BatteryService.percent <= 15 && !BatteryService.onAc ? Theme.pink : Theme.accentOutline
            }

            Rectangle {
                visible: BatteryService.chargeLimit > 0 && BatteryService.chargeLimit < 100
                x: parent.width * BatteryService.chargeLimit / 100 - 1
                width: 2
                height: parent.height
                color: Theme.fgDim
            }
        }

        StyledText {
            visible: text.length > 0
            text: BatteryService.timeText
            color: Theme.fgDim
        }

        InfoRow {
            label: "Draw"
            value: BatteryService.watts > 0 ? `${BatteryService.watts.toFixed(1)} W` : "—"
        }
        InfoRow {
            label: "Health"
            value: BatteryService.health > 0
                ? `${BatteryService.health}%` + (BatteryService.cycles > 0 ? ` · ${BatteryService.cycles} cycles` : "")
                : "—"
        }
        InfoRow {
            visible: !BatteryService.canSetLimit
            label: "Charge limit"
            value: BatteryService.chargeLimit > 0 ? `${BatteryService.chargeLimit}%` : "—"
        }

        Item {
            visible: BatteryService.canSetLimit
            width: content.width
            height: limitChip.implicitHeight

            StyledText {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "Charge limit"
                color: Theme.fgDim
            }

            ChipButton {
                id: limitChip
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: `${BatteryService.chargeLimit}%`
                active: BatteryService.chargeLimit < 100
                onClicked: BatteryService.cycleChargeLimit()
            }
        }
    }

    component InfoRow: Item {
        property string label
        property string value

        width: content.width
        height: 18

        StyledText {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: parent.label
            color: Theme.fgDim
        }

        StyledText {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: parent.value
            font.bold: true
            font.features: { "tnum": 1 }
        }
    }
}
