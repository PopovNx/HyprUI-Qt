pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Wayland

Singleton {
    id: root

    readonly property Toplevel toplevel: ToplevelManager.activeToplevel
    readonly property string title: toplevel?.title ?? ""
    readonly property string appClass: toplevel?.appId ?? ""
    readonly property string iconPath: resolveAppIcon(appClass)

    function resolveAppIcon(appId: string): string {
        if (!appId)
            return "";

        const entry = DesktopEntries.heuristicLookup(appId);
        const candidates = [entry?.icon, appId, appId.toLowerCase(), ...appId.split(".").reverse()];
        for (const name of candidates) {
            const path = name ? Quickshell.iconPath(name, true) : "";
            if (path)
                return path;
        }
        return "";
    }
}
