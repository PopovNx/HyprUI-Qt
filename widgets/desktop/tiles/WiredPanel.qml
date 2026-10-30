import QtQuick
import Quickshell
import qs.services
import qs.components

Column {
    id: root

    readonly property int activeCount: NetworkService.wiredConnections.filter(c => c.connected).length

    spacing: Theme.panel.spacing

    PanelHeader {
        width: parent.width
        icon: "󰈀"
        title: "Ethernet & VPN"
        subtitle: `${NetworkService.wiredConnections.length} profiles`

        ChipButton {
            interactive: false
            text: root.activeCount > 0 ? `${root.activeCount} up` : "Down"
            active: root.activeCount > 0
        }
    }

    PanelList {
        width: parent.width
        emptyText: "No wired profiles"

        model: ScriptModel {
            values: NetworkService.wiredConnections
            objectProp: "uuid"
        }

        delegate: ListRow {
            required property var modelData

            width: ListView.view.width
            icon: modelData.type === "Ethernet" ? "󰈀" : "󰖂"
            title: modelData.name
            meta: modelData.connected ? `${modelData.type} · ${modelData.device}` : modelData.type
            active: modelData.connected
            busy: modelData.busy
            failReason: NetworkService.failures[modelData.uuid] ?? ""
            onActionClicked: NetworkService.toggleConnection(modelData)
        }
    }
}
