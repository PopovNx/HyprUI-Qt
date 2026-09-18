import QtQuick
import Quickshell.Widgets
import qs.components
import qs.services

Row {
    id: root

    property real maxWidth: -1
    readonly property real chromeWidth: leftPadding + (appIcon.visible ? appIcon.implicitWidth : fallbackIcon.implicitWidth) + spacing
    readonly property real naturalWidth: visible ? chromeWidth + Math.min(titleLabel.implicitWidth, 420) : 0
    readonly property real maxTitleWidth: maxWidth >= 0 ? Math.max(0, Math.min(420, maxWidth - chromeWidth)) : 420

    spacing: 8
    leftPadding: 4
    anchors.verticalCenter: parent?.verticalCenter
    visible: Config.shows("activeWindow", true) && ActiveWindowService.title.length > 0

    IconImage {
        id: appIcon
        anchors.verticalCenter: parent.verticalCenter
        implicitSize: 16
        source: ActiveWindowService.iconPath
        visible: source != "" && status === Image.Ready
    }

    StyledText {
        id: fallbackIcon
        anchors.verticalCenter: parent.verticalCenter
        visible: !appIcon.visible
        text: "󰣆"
        font.pixelSize: 14
        color: Theme.purple
    }

    StyledText {
        id: titleLabel
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, root.maxTitleWidth)
        text: ActiveWindowService.title
        elide: Text.ElideRight
        color: Theme.fg
    }
}
