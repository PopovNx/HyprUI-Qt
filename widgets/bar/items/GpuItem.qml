import QtQuick
import qs.services
import qs.components

Pill {
    id: root

    readonly property var gpu: SystemStatsService.gpu
    readonly property bool laptopDgpu: gpu?.power !== undefined
    readonly property bool awake: laptopDgpu && gpu.power === "active"
    readonly property bool hasLoad: gpu?.usage !== null && gpu?.usage !== undefined
    readonly property string temp: SystemStatsService.formatTemp(gpu?.temp)

    visible: Config.shows("gpu", gpu !== null)
    icon: "󰢮"
    value: laptopDgpu && !(awake && hasLoad) ? "" : `${gpu?.usage ?? 0}%` + (temp ? `  ${temp}` : "")
    iconColor: laptopDgpu ? (awake ? Theme.pink : Theme.fgDim)
        : (gpu?.temp ?? 0) >= 85 ? Theme.pink : Theme.fgDim
    clickable: true

    onClicked: BarService.toggle("sys", root)
}
