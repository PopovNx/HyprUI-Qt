import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.WindowManager
import qs.components
import qs.services

StyledRect {
    id: root

    property string name: ""
    property real aspectRatio: 16 / 9

    readonly property int padding: 8
    readonly property int maxIcons: 5
    readonly property HyprlandWorkspace workspace: Hyprland.workspaces.values.find(w => w.name === name) ?? null
    readonly property Windowset windowset: WindowManager.windowsets.find(w => w.name === name) ?? null
    readonly property var windows: workspace?.toplevels.values ?? []
    readonly property bool occupied: windows.length > 0

    function refresh(): void {
        if (!occupied)
            return;
        if (view.hasContent)
            view.captureFrame();
        else
            view.restart();
    }

    implicitHeight: column.implicitHeight + padding * 2
    radius: Theme.radius
    color: Theme.surface
    border.width: 1
    border.color: state.containsMouse ? Theme.accentOutline : Theme.outline
    opacity: occupied ? 1 : 0.5

    Behavior on opacity { Anim {} }

    Column {
        id: column

        x: root.padding
        y: root.padding
        width: root.width - root.padding * 2
        spacing: 8

        Item {
            width: parent.width
            height: 20

            StyledText {
                id: label

                anchors.verticalCenter: parent.verticalCenter
                text: root.name
                font.bold: true
                color: root.occupied ? Theme.blue : Theme.fgDim
            }

            StyledText {
                anchors.left: label.right
                anchors.right: icons.left
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                text: root.windows[0]?.title ?? ""
                elide: Text.ElideRight
            }

            Row {
                id: icons

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                Repeater {
                    model: root.windows.slice(0, root.maxIcons)

                    IconImage {
                        required property HyprlandToplevel modelData

                        implicitSize: 16
                        source: ActiveWindowService.resolveAppIcon(modelData.wayland?.appId ?? "")
                    }
                }
            }
        }

        ClippingRectangle {
            width: parent.width
            height: width / root.aspectRatio
            radius: Theme.pillRadius
            color: Theme.layer

            ScreencopyView {
                id: view

                function restart(): void {
                    captureSource = null;
                    captureSource = Qt.binding(() => root.occupied ? root.windowset : null);
                }

                anchors.fill: parent
                captureSource: root.occupied ? root.windowset : null
                layer.enabled: hasContent
                layer.mipmap: true
                layer.smooth: true
                layer.textureSize: Qt.size(sourceSize.width / 2, sourceSize.height / 2)
            }

            StyledText {
                anchors.centerIn: parent
                visible: !root.occupied
                text: "Empty"
                color: Theme.fgDim
            }
        }
    }

    StateLayer {
        id: state

        onClicked: WorkspaceHistoryService.switchWorkspace(root.name)
    }
}
