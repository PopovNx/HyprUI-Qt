pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Pipewire

Singleton {
    id: root

    readonly property var micStreams: Pipewire.nodes.values.filter(n => n.type === PwNodeType.AudioInStream && !isInternal(n))
    readonly property var videoStreams: Pipewire.nodes.values.filter(n => n.properties["media.class"] === "Stream/Input/Video")

    readonly property var v4l2Holders: Helper.state.camera?.holders ?? []

    onV4l2HoldersChanged: if (v4l2Holders.length > 0) Hyprland.refreshToplevels()

    readonly property var apps: {
        const byName = {};
        const add = (kind, rawName, pid) => {
            const info = describe(rawName, pid);
            const key = info.name.toLowerCase();
            if (!byName[key])
                byName[key] = { name: info.name, icon: info.icon, mic: false, camera: false, screen: false };
            byName[key][kind] = true;
        };
        const streamName = n => n.properties["application.name"] || n.description || n.name;
        const streamPid = n => Number(n.properties["application.process.id"] ?? 0);

        for (const n of micStreams)
            add("mic", streamName(n), streamPid(n));
        for (const n of videoStreams)
            add(isCameraStream(n) ? "camera" : "screen", streamName(n), streamPid(n));
        for (const h of v4l2Holders)
            add("camera", h.comm, h.pid);

        return Object.values(byName).sort((a, b) => a.name.localeCompare(b.name));
    }

    readonly property int micCount: apps.filter(a => a.mic).length
    readonly property int cameraCount: apps.filter(a => a.camera).length
    readonly property int screenCount: apps.filter(a => a.screen).length
    readonly property bool active: apps.length > 0

    function isInternal(node: PwNode): bool {

        return `${node.name} ${node.properties["application.name"] ?? ""}`.toLowerCase().includes("cava");
    }

    function isCameraStream(node: PwNode): bool {
        return Pipewire.linkGroups.values.some(g => g.target === node && g.source
            && (["v4l2", "libcamera"].includes(g.source.properties["device.api"]) || /^(v4l2|libcamera)/.test(g.source.name)));
    }

    function describe(rawName: string, pid: int): var {
        const toplevel = pid > 0 ? Hyprland.toplevels.values.find(t => t.lastIpcObject?.pid === pid) : null;
        const appId = toplevel?.lastIpcObject?.class || (rawName ?? "").replace(/^\./, "").replace(/-wrapped$/, "");
        const entry = appId ? DesktopEntries.heuristicLookup(appId) : null;
        return {
            name: entry?.name || appId || "Unknown",
            icon: ActiveWindowService.resolveAppIcon(appId)
        };
    }

    PwObjectTracker {
        objects: Pipewire.nodes.values.filter(n => n.type === PwNodeType.AudioInStream || n.type === PwNodeType.Untracked)
    }
}
