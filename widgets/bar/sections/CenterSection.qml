import QtQuick
import qs.widgets.bar.items

Row {
    property real maxWidth: -1

    WorkspacesItem {
        maxWidth: parent.maxWidth
    }
}
