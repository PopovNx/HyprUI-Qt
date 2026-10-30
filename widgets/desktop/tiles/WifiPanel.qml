import QtQuick
import Quickshell
import Quickshell.Networking
import qs.services
import qs.components

Column {
    id: root

    spacing: Theme.panel.spacing

    PanelHeader {
        width: parent.width
        icon: "󰖩"
        title: "Wi-Fi"
        subtitle: !NetworkService.wifiEnabled ? "Disabled" : NetworkService.activeNetwork?.name ?? "Not connected"

        ChipButton {
            visible: NetworkService.wifiEnabled
            text: NetworkService.scanning ? "…" : "󰑐"
            active: NetworkService.scanning
            onClicked: NetworkService.setScanning(!NetworkService.scanning)
        }

        ChipButton {
            text: NetworkService.wifiEnabled ? "On" : "Off"
            active: NetworkService.wifiEnabled
            onClicked: NetworkService.setWifiEnabled(!NetworkService.wifiEnabled)
        }
    }

    PanelList {
        width: parent.width
        emptyText: NetworkService.wifiEnabled ? "No networks found" : "Wi-Fi is off"

        model: ScriptModel {
            values: NetworkService.wifiEnabled ? NetworkService.networks : []
        }

        delegate: ListRow {
            id: row

            required property WifiNetwork modelData

            width: ListView.view.width
            icon: "󰖩"

            title: modelData?.name ?? ""
            titleSuffix: modelData && modelData.security !== WifiSecurityType.Open ? "󰌾" : ""
            meta: `󰓅 ${Math.round((modelData?.signalStrength ?? 0) * 100)}%`
            active: modelData?.connected ?? false
            busy: modelData?.stateChanging ?? false
            onActionClicked: NetworkService.toggleNetwork(modelData)

            Connections {
                target: row.modelData
                function onConnectionFailed(reason) {
                    row.failReason = "";
                    row.failReason = NetworkService.wifiFailText(reason) || "unknown reason";
                }
            }
        }
    }
}
