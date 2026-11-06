import QtQuick
import qs.services
import qs.components

Pill {
    id: root

    readonly property string temp: SystemStatsService.formatTemp(SystemStatsService.cpuTemp)

    visible: Config.shows("cpu", true)
    icon: "󰍛"
    value: `${SystemStatsService.cpuUsage}%` + (temp ? `  ${temp}` : "")
    iconColor: SystemStatsService.cpuTemp >= 85 ? Theme.pink : Theme.fgDim
    clickable: true

    onClicked: BarService.toggle("sys", root)
}
