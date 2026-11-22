import QtQuick
import qs.services
import qs.components

Pill {
    id: root

    icon: "󰡨"
    value: DockerService.activeContainers.toString()
    iconColor: Theme.blue
    iconSize: 16
    valueSize: 13
    visible: Config.shows("docker", DockerService.available)
    clickable: true

    onClicked: BarService.toggle("docker", root)
}
