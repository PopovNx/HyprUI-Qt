import QtQuick
import qs.services

StyledRect {
    id: root

    default property alias content: column.data
    property alias spacing: column.spacing

    implicitWidth: Theme.panel.width
    implicitHeight: column.implicitHeight + Theme.panel.padY * 2
    radius: Theme.radius
    color: Theme.surface
    border.width: 1
    border.color: Theme.outline

    Column {
        id: column
        x: Theme.panel.padX
        y: Theme.panel.padY
        width: root.width - Theme.panel.padX * 2
        spacing: Theme.panel.spacing
    }
}
