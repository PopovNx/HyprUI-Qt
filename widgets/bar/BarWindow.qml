import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services

Scope {
    id: root

    property ShellScreen screen
    readonly property alias window: win
    readonly property bool popoutHere: BarService.isOpenOn(root.screen)

    PanelWindow {
        screen: root.screen
        anchors { top: true; left: true; right: true }
        implicitHeight: Theme.barHeight
        exclusiveZone: Theme.barHeight
        color: "transparent"
        mask: Region {}
        WlrLayershell.namespace: "bar-exclusion"
    }

    PanelWindow {
        id: win

        screen: root.screen
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        mask: Region {
            item: root.popoutHere ? fullArea : bar
            Region { item: popouts.drawer }
        }

        WlrLayershell.layer: WlrLayer.Top

        WlrLayershell.keyboardFocus: root.popoutHere && BarService.current === "secret" ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        WlrLayershell.namespace: "bar"

        Item {
            id: fullArea
            anchors.fill: parent
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.popoutHere
            acceptedButtons: Qt.AllButtons
            onPressed: BarService.close()
        }

        Popouts {
            id: popouts
            screen: root.screen
            anchors.fill: parent
        }

        BarLayout {
            id: bar
            screenName: root.screen?.name ?? ""
            anchors.left: parent.left
            anchors.right: parent.right
            height: Theme.barHeight
        }
    }
}
