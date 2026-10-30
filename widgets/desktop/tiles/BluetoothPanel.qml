import QtQuick
import Quickshell
import Quickshell.Bluetooth
import qs.services
import qs.components

Column {
    id: root

    spacing: Theme.panel.spacing

    PanelHeader {
        width: parent.width
        icon: "󰂯"
        title: "Bluetooth"
        subtitle: BluetoothService.statusText

        ChipButton {
            visible: BluetoothService.adapter !== null
            text: BluetoothService.powered ? "On" : "Off"
            active: BluetoothService.powered
            onClicked: BluetoothService.togglePower()
        }
    }

    PanelList {
        width: parent.width
        emptyText: BluetoothService.powered ? "No paired devices" : "Bluetooth is off"

        model: ScriptModel {
            values: BluetoothService.powered ? BluetoothService.devices : []
        }

        delegate: ListRow {
            required property BluetoothDevice modelData

            width: ListView.view.width
            icon: BluetoothService.glyph(modelData)
            title: modelData.name
            meta: {
                const parts = [modelData.connected ? "Connected" : "Paired"];
                if (modelData.batteryAvailable)
                    parts.push(`󰁹 ${Math.round(modelData.battery * 100)}%`);
                return parts.join(" · ");
            }
            active: modelData.connected
            busy: BluetoothService.isBusy(modelData)
            onActionClicked: BluetoothService.toggleDevice(modelData)
        }
    }
}
