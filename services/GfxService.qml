pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root

    readonly property var gfx: Helper.state.gfx ?? ({ available: false })
    readonly property bool available: gfx.available ?? false
    readonly property string mode: gfx.mode ?? ""
    readonly property string pendingMode: gfx.pendingMode ?? ""
    readonly property string action: gfx.action ?? ""
    readonly property var users: gfx.users ?? []

    function refresh(): void {
        if (available)
            Helper.call("gfx.refresh", {}, null);
    }
}
