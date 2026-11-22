import QtQuick
import qs.services
import qs.components

Pill {
    id: root

    readonly property var running: VmService.running

    visible: Config.shows("vm", VmService.available)
    icon: "󰍹"
    value: running.length === 0 ? "Off" : running.length === 1 ? running[0].name : `${running.length} running`
    iconColor: running.length > 0 ? Theme.purple : Theme.fgDim
    valueColor: running.length > 0 ? Theme.fg : Theme.fgDim
    iconSize: 15
    valueSize: 13
    clickable: true

    onClicked: BarService.toggle("vm", root)
}
