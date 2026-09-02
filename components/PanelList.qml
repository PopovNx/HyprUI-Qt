import QtQuick
import qs.services

ListView {
    id: root

    property string emptyText: "Nothing here"

    implicitHeight: Theme.panel.listHeight
    clip: true
    spacing: 4
    boundsBehavior: Flickable.StopAtBounds

    remove: Transition {
        Anim { property: "opacity"; to: 0; duration: Theme.anim.fast }
    }
    add: Transition {
        Anim { property: "opacity"; from: 0; to: 1 }
    }

    move: Transition {
        Anim { property: "y" }
        Anim { property: "opacity"; to: 1 }
    }
    displaced: Transition {
        Anim { property: "y" }
        Anim { property: "opacity"; to: 1 }
    }

    StyledText {
        parent: root
        anchors.horizontalCenter: parent.horizontalCenter
        y: 10
        visible: root.count === 0
        text: root.emptyText
        font.pixelSize: 12
        color: Theme.fgDim
    }

    Rectangle {
        parent: root
        anchors.right: parent.right
        width: 3
        radius: 2
        color: Theme.alpha(Theme.fg, 0.2)
        visible: root.visibleArea.heightRatio < 1
        height: Math.max(16, root.visibleArea.heightRatio * root.height)
        y: root.visibleArea.yPosition * root.height
        opacity: root.moving ? 1 : 0.5

        Behavior on opacity { Anim { duration: Theme.anim.fast } }
    }
}
