import QtQuick
import qs.services
import qs.components

Pill {
    id: root

    visible: Config.shows("battery", BatteryService.present)
    icon: BatteryService.icon
    value: `${BatteryService.percent}%`
    iconColor: BatteryService.charging || BatteryService.onAc ? Theme.blue
        : BatteryService.percent <= 15 ? Theme.pink : Theme.purple
    clickable: true

    onClicked: {
        BatteryService.refresh();
        BarService.toggle("battery", root);
    }
}
