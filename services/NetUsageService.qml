pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root

    readonly property var net: Helper.state.net ?? null
    readonly property var _zero: ({ rx: 0, tx: 0 })

    readonly property var samples: (net?.history ?? []).map(s => ({ rx: s[0], tx: s[1] }))
    readonly property var current: net?.current ?? _zero
    readonly property var last1m: net?.last1m ?? _zero
    readonly property var last10m: net?.last10m ?? _zero
    readonly property var avg1m: net?.avg1m ?? _zero

    function formatBytes(bytes: real): string {
        if (bytes >= 1e9)
            return `${(bytes / 1e9).toFixed(2)} GB`;
        if (bytes >= 1e6)
            return `${(bytes / 1e6).toFixed(1)} MB`;
        if (bytes >= 1e3)
            return `${(bytes / 1e3).toFixed(1)} KB`;
        return `${Math.round(bytes)} B`;
    }
}
