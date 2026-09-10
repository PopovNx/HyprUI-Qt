pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris

Singleton {
    id: root

    readonly property int barCount: 32
    property list<int> values: Array(barCount).fill(0)

    readonly property bool hasActivePlayback: Mpris.players.values.some(p => p.playbackState === MprisPlaybackState.Playing)

    onHasActivePlaybackChanged: if (!hasActivePlayback) values = Array(barCount).fill(0)

    Process {
        running: root.hasActivePlayback
        command: ["cava", "-p", Quickshell.shellPath("config/cava.conf")]
        stdout: SplitParser {
            onRead: line => {
                const parts = line.split(";");
                if (parts.length >= root.barCount)
                    root.values = parts.slice(0, root.barCount).map(v => parseInt(v) || 0);
            }
        }
    }
}
