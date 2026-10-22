import QtQuick
import qs.components
import qs.services

Row {
    id: root

    readonly property int barWidth: 4
    readonly property int maxHeight: 34

    height: maxHeight + 2
    spacing: Math.max(2, (width - CavaService.barCount * barWidth) / (CavaService.barCount - 1))

    Repeater {
        model: CavaService.barCount

        Rectangle {
            required property int index

            anchors.bottom: parent.bottom
            width: root.barWidth
            height: Math.max(2, Math.round((CavaService.values[index] ?? 0) / 100 * root.maxHeight))
            radius: width / 2
            opacity: CavaService.hasActivePlayback ? 1 : 0.3

            gradient: Gradient {
                GradientStop { position: 0; color: Theme.alpha(Theme.pink, 0.8) }
                GradientStop { position: 1; color: Theme.alpha(Theme.blue, 0.75) }
            }

            Behavior on height { NumberAnimation { duration: 60; easing.type: Easing.OutQuad } }
            Behavior on opacity { Anim {} }
        }
    }
}
