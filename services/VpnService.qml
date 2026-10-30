pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root

    readonly property var tailscale: Helper.state.vpn?.tailscale ?? ({ available: false })
    readonly property var zerotier: Helper.state.vpn?.zerotier ?? ({ available: false })
    readonly property var warp: Helper.state.vpn?.warp ?? ({ available: false })
    readonly property var wireguard: Helper.state.vpn?.wireguard ?? ({ available: false })

    readonly property bool tailscaleUp: tailscale.available && tailscale.state === "Running"
    readonly property bool warpUp: warp.available && warp.status === "Connected"
    readonly property var tunnels: wireguard.tunnels ?? []
    readonly property var ztNetworks: zerotier.networks ?? []
    readonly property var tsPeers: tailscale.peers ?? []

    readonly property int upCount: (tailscaleUp ? 1 : 0) + (warpUp ? 1 : 0)
        + tunnels.filter(t => t.state === "active").length
        + ztNetworks.filter(n => n.status === "OK").length

    readonly property int count: (tailscale.available ? 1 : 0) + (warp.available ? 1 : 0) + tunnels.length + ztNetworks.length

    property bool live: false
    onLiveChanged: Helper.call("vpn.live", { up: live }, null)

    Connections {
        target: Helper
        function onReadyChanged() {
            if (Helper.ready && root.live)
                Helper.call("vpn.live", { up: true }, null);
        }
    }

    property var failures: ({})

    function setTailscale(up: bool): void {
        _call("tailscale", "vpn.tailscale", { up });
    }

    function setWarp(up: bool): void {
        _call("warp", "vpn.warp", { up });
    }

    function setTunnel(name: string, up: bool): void {
        _call(`wg:${name}`, "vpn.wg", { name, up });
    }

    function copy(text: string): void {
        Helper.copy(text);
    }

    function _call(key: string, cmd: string, args: var): void {
        _setFailure(key, "");
        Helper.call(cmd, args, (ok, error) => {
            if (!ok)
                _setFailure(key, error);
        });
    }

    function _setFailure(key: string, reason: string): void {
        const next = Object.assign({}, failures);
        if (reason)
            next[key] = reason;
        else
            delete next[key];
        failures = next;
    }
}
