pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

Singleton {
    id: root

    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property PwNode source: Pipewire.defaultAudioSource
    readonly property int volume: Math.round((sink?.audio?.volume ?? 0) * 100)
    readonly property bool muted: sink?.audio?.muted ?? false

    readonly property var _nodes: Pipewire.nodes.values
    readonly property var sinks: _nodes.filter(n => n.type === PwNodeType.AudioSink)
    readonly property var sources: _nodes.filter(n => n.type === PwNodeType.AudioSource)

    readonly property var playback: _nodes.filter(n => n.type === PwNodeType.AudioOutStream)
    readonly property var recording: _nodes.filter(n => n.type === PwNodeType.AudioInStream && !RecordingService.isInternal(n))

    function stepVolume(up: bool): void {
        if (!sink?.ready)
            return;
        sink.audio.muted = false;
        sink.audio.volume = Math.max(0, Math.min(1.5, sink.audio.volume + (up ? 0.05 : -0.05)));
    }

    function toggleMute(): void {
        if (sink?.ready)
            sink.audio.muted = !sink.audio.muted;
    }

    function setVolume(node: PwNode, value: real): void {
        if (!node?.ready || !node.audio)
            return;
        node.audio.muted = false;
        node.audio.volume = Math.max(0, Math.min(1.5, value));
    }

    function setMuted(node: PwNode, muted: bool): void {
        if (node?.ready && node.audio)
            node.audio.muted = muted;
    }

    function setDefault(node: PwNode): void {
        if (node.type === PwNodeType.AudioSink)
            Pipewire.preferredDefaultAudioSink = node;
        else
            Pipewire.preferredDefaultAudioSource = node;
    }

    function deviceName(node: PwNode): string {
        return node?.nickname || node?.description || node?.name || "Unknown device";
    }

    function describeStream(node: PwNode): var {
        const p = node.properties;
        const raw = p["application.name"] || p["application.process.binary"] || node.description || node.name;
        const info = RecordingService.describe(raw, Number(p["application.process.id"] ?? 0));
        const iconName = p["application.icon-name"];
        const title = p["media.name"] ?? "";
        return {
            name: info.name,
            title: title !== info.name && title !== raw ? title : "",
            icon: (iconName ? Quickshell.iconPath(iconName, true) : "") || info.icon
        };
    }

    PwObjectTracker {
        objects: [root.sink, root.source, ...root.sinks, ...root.sources, ...root.playback, ...root.recording].filter(n => n)
    }
}
