pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root

    readonly property var sys: Helper.state.sys ?? null

    readonly property int cpuUsage: sys?.cpu?.usage ?? 0

    readonly property real cpuTemp: sys?.cpu?.temp ?? -1
    readonly property int ramUsage: sys?.ram?.usage ?? 0
    readonly property var ram: sys?.ram ?? ({})

    readonly property var gpus: sys?.gpus ?? []
    readonly property var gpu: gpus[0] ?? null

    readonly property var disks: sys?.disks ?? []

    function formatSize(bytes: real): string {
        const units = ["B", "KB", "MB", "GB", "TB"];
        let i = 0;
        while (bytes >= 1024 && i < units.length - 1) {
            bytes /= 1024;
            i++;
        }
        return `${bytes >= 100 || i === 0 ? Math.round(bytes) : bytes.toFixed(1)} ${units[i]}`;
    }

    function formatTemp(t: var): string {
        return t === null || t === undefined || t < 0 ? "" : `${Math.round(t)}°`;
    }

    function powerText(power: string): string {
        return ({ active: "awake", suspended: "asleep", "": "powered off" })[power] ?? power;
    }

    function openMonitor(): void {
        Config.openSystemMonitor();
    }
}
