pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Networking

Singleton {
    id: root

    readonly property WifiDevice wifiDevice: Networking.devices.values.find(d => d.type === DeviceType.Wifi) ?? null
    readonly property bool wifiEnabled: Networking.wifiEnabled
    readonly property bool scanning: wifiDevice?.scannerEnabled ?? false

    readonly property var networks: (wifiDevice?.networks.values ?? [])
        .filter(n => n.name.length > 0)
        .sort((a, b) => (b.connected - a.connected)
            || (Math.round(b.signalStrength * 4) - Math.round(a.signalStrength * 4))
            || a.name.localeCompare(b.name))
    readonly property WifiNetwork activeNetwork: networks.find(n => n.connected) ?? null

    function setWifiEnabled(on: bool): void {
        Networking.wifiEnabled = on;
    }

    function setScanning(on: bool): void {
        if (wifiDevice)
            wifiDevice.scannerEnabled = on;
        if (on)
            scanTimeout.restart();
        else
            scanTimeout.stop();
    }

    Timer {
        id: scanTimeout
        interval: 30000
        onTriggered: root.setScanning(false)
    }

    function toggleNetwork(network: WifiNetwork): void {
        if (network.connected) {
            network.disconnect();
            return;
        }
        if (!network.known)
            _newNetwork = network;
        network.connect();
    }

    property WifiNetwork _newNetwork: null

    Connections {
        target: root._newNetwork
        function onConnectionFailed(reason) {
            const network = root._newNetwork;
            root._newNetwork = null;
            network.forget();
        }
        function onConnectedChanged() {
            if (root._newNetwork?.connected)
                root._newNetwork = null;
        }
    }

    function wifiFailText(reason: int): string {
        switch (reason) {
        case ConnectionFailReason.NoSecrets:
            return "no password";
        case ConnectionFailReason.WifiClientFailed:
            return "authentication failed";
        case ConnectionFailReason.WifiAuthTimeout:
            return "timeout";
        case ConnectionFailReason.WifiNetworkLost:
            return "network lost";
        case ConnectionFailReason.WifiClientDisconnected:
            return "disconnected";
        default:
            return "";
        }
    }

    readonly property var wiredConnections: (Helper.state.nm?.profiles ?? []).filter(p => !p.external).map(p => Object.assign({}, p, {
            connected: p.state === "activated",
            busy: p.state === "activating" || p.state === "deactivating"
        }))

    property var failures: ({})

    function toggleConnection(conn): void {
        const uuid = conn.uuid;
        _setFailure(uuid, "");
        Helper.call(conn.connected ? "nm.down" : "nm.up", { uuid }, (ok, error) => {
            if (!ok)
                _setFailure(uuid, error);
        });
    }

    function _setFailure(uuid: string, reason: string): void {
        const next = Object.assign({}, failures);
        if (reason)
            next[uuid] = reason;
        else
            delete next[uuid];
        failures = next;
    }

    readonly property var secretRequests: Helper.state.secrets?.requests ?? []

    function answerSecrets(id: string, values: var): void {
        Helper.call("nm.secrets", { request: id, secrets: values }, null);
    }

    function cancelSecrets(id: string): void {
        Helper.call("nm.secrets", { request: id, cancel: true }, null);
    }
}
