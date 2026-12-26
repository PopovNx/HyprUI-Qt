import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.services

PanelWindow {
    id: root

    readonly property var rows: Config.desktop.overview.rows
    readonly property var names: [].concat(...rows)
    readonly property int columns: Math.max(1, ...rows.map(r => r.length))
    readonly property real cellWidth: (width - grid.spacing * (columns - 1)) / columns
    readonly property HyprlandMonitor monitor: Hyprland.monitorFor(screen)
    readonly property bool exposed: !special && (monitor?.activeWorkspace?.toplevels.values.length ?? 0) === 0

    property string special: monitor?.lastIpcObject.specialWorkspace?.name ?? ""

    property int cursor: 0

    signal refresh(name: string)

    anchors.bottom: true
    margins.bottom: 28

    implicitWidth: (screen?.width ?? 0) - (Theme.panel.width + 56) * 2
    implicitHeight: grid.implicitHeight
    color: "transparent"

    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "desktop"
    exclusionMode: ExclusionMode.Ignore

    IdleMonitor {
        id: idle

        timeout: 60
    }

    Timer {
        interval: 1000 / Math.max(1, root.names.length)
        running: root.exposed && !idle.isIdle && root.names.length > 0
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            root.refresh(root.names[root.cursor % root.names.length]);
            root.cursor = (root.cursor + 1) % root.names.length;
        }
    }

    Connections {
        target: Hyprland

        function onRawEvent(event: HyprlandEvent): void {
            if (event.name !== "activespecial")
                return;
            const [name, monitor] = event.data.split(",");
            if (monitor === root.monitor?.name)
                root.special = name;
        }
    }

    Column {
        id: grid

        width: parent.width
        spacing: 16

        Repeater {
            model: root.rows

            Row {
                id: row

                required property var modelData

                spacing: grid.spacing

                Repeater {
                    model: row.modelData

                    WorkspacePreview {
                        id: preview

                        required property string modelData

                        name: modelData
                        aspectRatio: (root.screen?.width ?? 16) / (root.screen?.height ?? 9)
                        width: root.cellWidth

                        Connections {
                            target: root

                            function onRefresh(name: string): void {
                                if (name === preview.name)
                                    preview.refresh();
                            }
                        }
                    }
                }
            }
        }
    }
}
