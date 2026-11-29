import QtQuick
import qs.components
import qs.services

StyledRect {
    id: root

    visible: Config.shows("claude", ClaudeService.available)
    implicitWidth: row.implicitWidth + 16
    implicitHeight: 24
    radius: Theme.pillRadius

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6

        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: "✦"
            font.pixelSize: 12
            color: ClaudeService.anyHigh ? Theme.pink : Theme.fgDim
        }

        Repeater {
            model: ClaudeService.visibleAccounts

            Row {
                id: entry

                required property var modelData
                required property int index

                readonly property int pct: ClaudeService.barPercent(modelData, ClaudeService.now)
                readonly property color baseColor: ClaudeService.colorFor(modelData.color)

                anchors.verticalCenter: parent.verticalCenter
                spacing: 6

                StyledText {
                    visible: entry.index > 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: "·"
                    font.pixelSize: 11
                    color: Theme.fgDim
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: entry.pct < 0 ? "—" : `${entry.pct}%`
                    font.pixelSize: 12
                    font.bold: true
                    font.features: ({ "tnum": 1 })
                    color: entry.pct < 0 ? Theme.fgDim : entry.pct >= ClaudeService.warnThreshold ? Theme.pink : entry.baseColor
                }
            }
        }
    }

    StateLayer {
        onClicked: BarService.toggle("claude", root)
    }
}
