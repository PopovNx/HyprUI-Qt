import QtQuick
import qs.services
import qs.components

Pill {
    id: root

    visible: Config.shows("ram", true)
    icon: "󰾆"
    value: `${SystemStatsService.ramUsage}%`
    clickable: true

    onClicked: BarService.toggle("sys", root)
}
