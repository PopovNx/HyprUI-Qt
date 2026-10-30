import QtQuick
import Quickshell
import qs.services
import qs.components

Column {
    id: root

    spacing: Theme.panel.spacing

    property var expanded: ({})

    function toggleExpanded(key: string): void {
        const next = Object.assign({}, expanded);
        next[key] = !next[key];
        expanded = next;
    }

    readonly property var rows: {
        const out = [];
        const ts = VpnService.tailscale;
        const peers = VpnService.tsPeers;
        out.push({
            key: "tailscale", kind: "main", icon: "󰖂", title: "Tailscale",
            meta: !ts.available ? ts.error ?? "Not available"
                : ts.state === "Running" ? `${peers.filter(p => p.online).length}/${peers.length} online · ${ts.ip}`
                : ts.state === "NeedsLogin" ? "Needs login: tailscale up"
                : ts.state,
            active: VpnService.tailscaleUp,
            busy: ts.state === "Starting",

            actionable: ts.available && (ts.state === "Running" || ts.state === "Stopped"),
            childCount: VpnService.tailscaleUp ? peers.length : 0,
            toggle: () => VpnService.setTailscale(!VpnService.tailscaleUp)
        });
        if (VpnService.tailscaleUp && expanded.tailscale)
            for (const p of peers)
                out.push({
                    key: `ts:${p.id}`, kind: "sub", title: p.name, detail: p.ip, copy: p.ip,
                    on: p.online, hint: p.online ? p.os : p.lastSeen ? `seen ${p.lastSeen.slice(0, 10)}` : "offline"
                });

        const warp = VpnService.warp;
        out.push({
            key: "warp", kind: "main", icon: "󰅟", title: "Cloudflare WARP",
            meta: !warp.available ? warp.error ?? "Not available"
                : [warp.status, warp.status === "Connected" ? warp.mode : warp.reason].filter(s => s).join(" · "),
            active: VpnService.warpUp,
            busy: warp.available && /ing$/.test(warp.status),
            actionable: warp.available,
            toggle: () => VpnService.setWarp(!VpnService.warpUp)
        });

        const wg = VpnService.wireguard;
        if (!wg.available)
            out.push({ key: "wg", kind: "main", icon: "󰒃", title: "WireGuard", meta: wg.error ?? "Not available", actionable: false });
        for (const t of VpnService.tunnels)
            out.push({
                key: `wg:${t.name}`, kind: "main", icon: "󰒃", title: t.name,
                meta: t.up
                    ? [(t.addresses[0] ?? "").replace(/\/(32|128)$/, ""), `↓${NetUsageService.formatBytes(t.rx)} ↑${NetUsageService.formatBytes(t.tx)}`].filter(s => s).join(" · ")
                    : `WireGuard · ${t.state}`,
                active: t.state === "active",
                busy: t.state === "activating" || t.state === "deactivating",
                actionable: true,
                toggle: () => VpnService.setTunnel(t.name, t.state !== "active")
            });

        const zt = VpnService.zerotier;
        out.push({
            key: "zerotier", kind: "main", icon: "󰛳", title: "ZeroTier",
            meta: !zt.available ? zt.error ?? "Not available"
                : `${zt.address} · ${zt.online ? "online" : "offline"} · ${VpnService.ztNetworks.length} networks`,
            active: zt.available && zt.online,
            childCount: VpnService.ztNetworks.length,

            actionable: false
        });
        for (const n of expanded.zerotier ? VpnService.ztNetworks : []) {
            const ip = (n.addresses ?? []).find(a => a.includes(".")) ?? n.addresses?.[0] ?? "";
            out.push({
                key: `zt:${n.id}`, kind: "sub", title: n.name || n.id, detail: ip.split("/")[0], copy: ip.split("/")[0] || n.id,
                on: n.status === "OK", hint: n.status === "OK" ? n.device : n.status.toLowerCase().replace(/_/g, " ")
            });
        }

        const missing = ["tailscale", "warp", "zerotier"].filter(k => VpnService[k].missing);
        return out.filter(r => !missing.includes(r.key));
    }

    PanelHeader {
        width: parent.width
        icon: "󰖂"
        title: "VPN"
        subtitle: `${VpnService.count} connections`

        ChipButton {
            interactive: false
            text: VpnService.upCount > 0 ? `${VpnService.upCount} up` : "Down"
            active: VpnService.upCount > 0
        }
    }

    PanelList {
        emptyText: "No VPNs on this machine"
        width: parent.width
        spacing: 2

        model: ScriptModel {
            values: root.rows
            objectProp: "key"
        }

        delegate: Item {
            id: cell

            required property var modelData

            width: ListView.view.width
            height: loader.item?.implicitHeight ?? 0

            Loader {
                id: loader
                width: parent.width
                sourceComponent: cell.modelData.kind === "main" ? mainRow : subRow
            }

            Component {
                id: mainRow

                ListRow {
                    readonly property int childCount: cell.modelData.childCount ?? 0

                    icon: cell.modelData.icon
                    title: cell.modelData.title

                    titleSuffix: childCount > 0 ? `${root.expanded[cell.modelData.key] ? "▾" : "▸"} ${childCount}` : ""
                    clickable: childCount > 0
                    onClicked: root.toggleExpanded(cell.modelData.key)
                    meta: cell.modelData.meta
                    active: cell.modelData.active ?? false
                    busy: cell.modelData.busy ?? false
                    actionable: cell.modelData.actionable
                    failReason: VpnService.failures[cell.modelData.key] ?? ""
                    onActionClicked: cell.modelData.toggle()
                }
            }

            Component {
                id: subRow

                SubRow {
                    row: cell.modelData
                }
            }
        }
    }

    component SubRow: StyledRect {
        id: sub

        property var row
        property bool copied: false

        implicitHeight: 26
        radius: 7

        Rectangle {
            id: dot
            x: 8 + 30 / 2 - width / 2
            anchors.verticalCenter: parent.verticalCenter
            width: 6
            height: 6
            radius: 3
            color: sub.row.on ? Theme.blue : Theme.alpha(Theme.fg, 0.25)
        }

        StyledText {
            id: name
            anchors.left: parent.left
            anchors.leftMargin: 8 + 30 + 10
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, parent.width * 0.4)
            text: sub.row.title
            elide: Text.ElideRight
            font.pixelSize: 12
            color: sub.row.on ? Theme.fg : Theme.fgDim
        }

        StyledText {
            anchors.left: name.right
            anchors.leftMargin: 8
            anchors.right: detail.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            text: sub.row.hint ?? ""
            elide: Text.ElideRight
            font.pixelSize: 10
            font.letterSpacing: 0.4
            color: Theme.fgDim
        }

        StyledText {
            id: detail
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            text: sub.copied ? "copied" : sub.row.detail ?? ""
            font.pixelSize: 11
            color: sub.copied ? Theme.blue : Theme.fgDim
        }

        Timer {
            id: copiedTimer
            interval: 1200
            onTriggered: sub.copied = false
        }

        StateLayer {
            disabled: !sub.row.copy
            onClicked: {
                VpnService.copy(sub.row.copy);
                sub.copied = true;
                copiedTimer.restart();
            }
        }
    }
}
