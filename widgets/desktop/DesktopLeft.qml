import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services
import qs.widgets.desktop.health
import qs.widgets.desktop.netusage
import qs.widgets.desktop.player

PanelWindow {
    anchors {
        bottom: true
        left: true
    }
    margins {
        left: 28
        bottom: 28
    }

    implicitWidth: Theme.panel.width
    implicitHeight: column.implicitHeight
    color: "transparent"

    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "desktop"
    exclusionMode: ExclusionMode.Ignore

    Column {
        id: column
        width: parent.width
        spacing: 12

        HealthCard {
            visible: Config.desktop.health
            width: parent.width
        }

        NetUsageCard {
            visible: Config.desktop.netUsage
            width: parent.width
        }

        MprisPlayerCardContent {
            width: parent.width
        }
    }
}
