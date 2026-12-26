import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.components
import qs.services

PanelWindow {
    id: root

    readonly property bool active: NotificationService.popups.length > 0

    onActiveChanged: active ? visible = true : hide.start()

    anchors { top: true; bottom: true; right: true }
    margins { top: Theme.radius + 4; bottom: 16; right: 8 }
    implicitWidth: Theme.notification.width
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: 0
    color: "transparent"
    visible: false
    mask: Region { item: cards }

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "notifications"

    Timer {
        id: hide

        interval: Theme.anim.slow
        onTriggered: root.visible = root.active
    }

    ListView {
        id: cards

        width: parent.width
        height: Math.min(contentHeight, parent.height)
        spacing: 8
        interactive: false

        model: ScriptModel {
            values: NotificationService.popups
        }

        delegate: NotificationCard {}

        add: Transition {
            ParallelAnimation {
                Anim { property: "x"; from: Theme.notification.width; to: 0; duration: Theme.anim.slow; easing.bezierCurve: Theme.anim.emphasizedDecel }
                Anim { property: "opacity"; from: 0; to: 1; duration: Theme.anim.normal }
            }
        }

        remove: Transition {
            ParallelAnimation {
                Anim { property: "x"; to: Theme.notification.width; duration: Theme.anim.normal; easing.bezierCurve: Theme.anim.emphasizedAccel }
                Anim { property: "opacity"; to: 0; duration: Theme.anim.normal }
            }
        }

        displaced: Transition {
            ParallelAnimation {
                Anim { property: "y"; duration: Theme.anim.normal; easing.bezierCurve: Theme.anim.emphasized }
                Anim { property: "x"; to: 0; duration: Theme.anim.normal }
                Anim { property: "opacity"; to: 1; duration: Theme.anim.normal }
            }
        }
    }
}
