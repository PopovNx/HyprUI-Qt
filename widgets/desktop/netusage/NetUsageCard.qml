import QtQuick
import qs.components
import qs.services

PanelCard {
    id: root

    readonly property int barCount: 60
    readonly property int maxBarHeight: 36

    readonly property var chart: {
        const recent = NetUsageService.samples.slice(-barCount);
        const peak = Math.max(1024, ...recent.map(s => s.rx + s.tx));
        const pad = barCount - recent.length;
        return Array.from({ length: barCount }, (_, i) => {
            const s = recent[i - pad] ?? { rx: 0, tx: 0 };
            const total = s.rx + s.tx;
            if (total === 0)
                return { rxH: 1, txH: 1 };
            const h = Math.max(3, Math.round(total / peak * maxBarHeight));
            const rxH = Math.max(1, Math.round(h * s.rx / total));
            return { rxH, txH: Math.max(1, h - rxH) };
        });
    }

    PanelHeader {
        width: parent.width
        icon: "󰛳"
        title: "Network"
    }

    Row {
        width: parent.width
        height: root.maxBarHeight + 1
        spacing: 1

        Repeater {
            model: root.barCount

            Column {
                required property int index
                readonly property var bar: root.chart[index]

                anchors.bottom: parent.bottom
                width: (parent.width - (root.barCount - 1)) / root.barCount
                spacing: 1

                Rectangle {
                    width: parent.width
                    height: parent.bar.txH
                    radius: 1
                    color: Theme.alpha(Theme.pink, 0.75)
                }
                Rectangle {
                    width: parent.width
                    height: parent.bar.rxH
                    radius: 1
                    color: Theme.alpha(Theme.blue, 0.75)
                }
            }
        }
    }

    Column {
        width: parent.width
        spacing: 4

        StatRow {
            dim: true
            cells: ["1 min", "10 min", "avg/s"]
        }
        StatRow {
            label: "↓"
            labelColor: Theme.blue
            cells: [NetUsageService.last1m.rx, NetUsageService.last10m.rx, NetUsageService.avg1m.rx].map((v, i) => NetUsageService.formatBytes(v) + (i === 2 ? "/s" : ""))
        }
        StatRow {
            label: "↑"
            labelColor: Theme.pink
            cells: [NetUsageService.last1m.tx, NetUsageService.last10m.tx, NetUsageService.avg1m.tx].map((v, i) => NetUsageService.formatBytes(v) + (i === 2 ? "/s" : ""))
        }
    }

    component StatRow: Item {
        id: row

        property string label
        property color labelColor: Theme.fg
        property list<string> cells
        property bool dim: false

        width: parent.width
        implicitHeight: 16

        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: row.label
            font.pixelSize: 12
            font.bold: true
            color: row.labelColor
        }

        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter

            Repeater {
                model: 3

                StyledText {
                    required property int index
                    readonly property string modelData: row.cells[index] ?? ""

                    width: index === 2 ? 96 : 80
                    horizontalAlignment: Text.AlignRight
                    text: row.dim ? modelData.toUpperCase() : modelData
                    font.pixelSize: row.dim ? 10 : 11
                    font.bold: !row.dim
                    font.letterSpacing: row.dim ? 0.8 : 0
                    font.features: { "tnum": 1 }
                    color: row.dim ? Theme.alpha(Theme.fgDim, 0.7) : index === 2 ? Theme.alpha(Theme.fgDim, 0.9) : Theme.fg
                }
            }
        }
    }
}
