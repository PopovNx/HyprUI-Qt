pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Bluetooth

Singleton {
    id: root

    readonly property BluetoothAdapter adapter: Bluetooth.defaultAdapter
    readonly property bool powered: adapter?.enabled ?? false

    readonly property var devices: Bluetooth.devices.values
        .filter(d => d.paired)
        .sort((a, b) => (b.connected - a.connected) || a.name.localeCompare(b.name))
    readonly property int connectedCount: devices.filter(d => d.connected).length

    readonly property string statusText: !adapter ? "No adapter" : !powered ? "Disabled" : connectedCount > 0 ? `${connectedCount} connected` : "Enabled"

    function togglePower(): void {
        if (adapter)
            adapter.enabled = !adapter.enabled;
    }

    function toggleDevice(device: BluetoothDevice): void {
        if (device.connected)
            device.disconnect();
        else
            device.connect();
    }

    function isBusy(device: BluetoothDevice): bool {
        return device.state === BluetoothDeviceState.Connecting || device.state === BluetoothDeviceState.Disconnecting;
    }

    function glyph(device: BluetoothDevice): string {
        const icon = device.icon ?? "";
        if (icon.startsWith("audio-head") || icon.startsWith("audio-card"))
            return "󰋋";
        if (icon === "input-mouse")
            return "󰍽";
        if (icon === "input-keyboard")
            return "󰌌";
        if (icon === "input-gaming")
            return "󰊴";
        if (icon === "phone")
            return "󰏲";
        return "󰂯";
    }
}
