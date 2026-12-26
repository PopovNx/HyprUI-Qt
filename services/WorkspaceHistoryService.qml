pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland

Singleton {
    id: root

    readonly property int maxEntries: 8

    property list<string> stack: []
    property string activeWorkspaceName: ""

    readonly property list<string> _existing: Hyprland.workspaces.values.map(w => w.name)

    function switchWorkspace(name: string): void {
        if (!name)
            return;
        const special = name.startsWith("special:");
        const target = name.replace(/^special:/, "");
        if (Hyprland.usingLua) {
            const arg = JSON.stringify(target);
            Hyprland.dispatch(special ? `hl.dsp.workspace.toggle_special(${arg})` : `hl.dsp.focus({ workspace = ${arg} })`);
        } else {
            Hyprland.dispatch(`${special ? "togglespecialworkspace" : "workspace"} ${target}`);
        }
        _touch(name);
    }

    function _touch(name: string): void {
        if (!name || name === "empty")
            return;
        activeWorkspaceName = name;
        stack = [name, ...stack.filter(s => s !== name)].slice(0, maxEntries);
    }

    function _sync(): void {
        const existing = new Set(_existing);
        const kept = stack.filter(s => existing.has(s));
        const added = _existing.filter(n => !kept.includes(n) && n !== "empty" && !n.startsWith("special:"));
        stack = [...kept, ...added].slice(0, maxEntries);
    }

    on_ExistingChanged: _sync()

    Connections {
        target: Hyprland

        function onFocusedWorkspaceChanged(): void {
            root._touch(Hyprland.focusedWorkspace?.name ?? "");
        }

        function onRawEvent(event: HyprlandEvent): void {

            if (event.name === "activespecial") {
                const name = event.data.split(",")[0];
                root._touch(name || Hyprland.focusedWorkspace?.name || "");
            }
        }
    }
}
