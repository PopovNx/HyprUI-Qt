pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland

Singleton {
    id: root

    property string current: ""
    property string screenName: ""
    property var barScreenNames: []
    property Item owner: null
    property real anchorX: 0
    property QsMenuHandle trayMenu: null

    function isOpenOn(screen: ShellScreen): bool {
        return current !== "" && screen !== null && (screenName === "" || screenName === screen.name);
    }

    function _screenOf(item: Item): string {
        for (let p = item; p; p = p.parent) {
            if (p.screenName !== undefined)
                return p.screenName;
        }
        return "";
    }

    function toggle(name: string, item: Item): void {
        if (current === name && owner === item) {
            close();
            return;
        }
        anchorX = item.mapToItem(null, item.width / 2, 0).x;
        owner = item;
        screenName = _screenOf(item);
        current = name;
    }

    function openCentered(name: string): void {
        const focused = Hyprland.focusedMonitor?.name ?? "";
        const target = focused && barScreenNames.includes(focused) ? focused : (barScreenNames[0] ?? "");
        anchorX = -1;
        owner = null;
        screenName = target;
        current = name;
    }

    function toggleTray(item: Item, menu: QsMenuHandle): void {
        if (!(current === "tray" && owner === item))
            trayMenu = menu;
        toggle("tray", item);
    }

    function close(): void {
        current = "";
        screenName = "";
        owner = null;
    }

    readonly property int _secretCount: NetworkService.secretRequests.length
    on_SecretCountChanged: {
        if (_secretCount > 0 && current !== "secret")
            openCentered("secret");
        else if (_secretCount === 0 && current === "secret")
            close();
    }

    Connections {
        target: Hyprland

        function onFocusedWorkspaceChanged() { if (root.current !== "secret") root.close(); }
        function onActiveToplevelChanged() { if (root.current !== "secret") root.close(); }
    }
}
