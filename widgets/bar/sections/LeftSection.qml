import QtQuick
import qs.widgets.bar.items

Row {
    property real maxWidth: -1
    readonly property real naturalWidth: activeWindow.naturalWidth

    spacing: 8

    ActiveWindowItem {
        id: activeWindow
        maxWidth: parent.maxWidth
    }
}
