import QtQuick
import qs.components
import qs.services

Row {
    id: root

    property real maxWidth: -1

    visible: Config.shows("workspaces", true)
    spacing: 5
    anchors.verticalCenter: parent?.verticalCenter

    Repeater {
        id: repeater
        model: WorkspaceHistoryService.stack

        StyledRect {
            id: ws

            required property int index
            required property string modelData
            readonly property bool active: modelData === WorkspaceHistoryService.activeWorkspaceName
            readonly property real pillWidth: Math.max(28, label.implicitWidth + 14)
            readonly property real cumulativeWidth: {
                void repeater.count;
                let w = pillWidth;
                for (let i = 0; i < index; i++) {
                    const prev = repeater.itemAt(i);
                    if (prev)
                        w += prev.pillWidth + root.spacing;
                }
                return w;
            }

            visible: index === 0 || root.maxWidth < 0 || cumulativeWidth <= root.maxWidth
            implicitWidth: pillWidth
            implicitHeight: 24
            radius: Theme.buttonRadius
            color: active ? Theme.accentFill : Theme.layer
            border.width: 1
            border.color: active ? Theme.accentOutline : "transparent"

            StyledText {
                id: label
                anchors.centerIn: parent
                text: ws.modelData.replace(/^special:/, "")
                font.pixelSize: 11
                font.bold: ws.active
                color: ws.active ? Theme.fg : Theme.fgDim
            }

            StateLayer {
                onClicked: WorkspaceHistoryService.switchWorkspace(ws.modelData)
            }
        }
    }
}
