import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Notifications
import qs.components
import qs.services

StyledRect {
    id: root

    required property Notification modelData
    readonly property Notification n: modelData

    property string appName: n?.appName ?? ""
    property string summary: n?.summary ?? ""
    property string body: n?.body ?? ""
    property string imageSource: n ? NotificationService.imageFor(n) : ""
    property string appIcon: n ? NotificationService.iconFor(n) : ""
    property int urgency: n?.urgency ?? NotificationUrgency.Normal
    property int timeout: n ? NotificationService.timeoutFor(n) : 0
    property var buttons: n ? NotificationService.buttonsFor(n) : []

    function sync(): void {
        if (!n)
            return;
        appName = n.appName;
        summary = n.summary;
        body = n.body;
        imageSource = NotificationService.imageFor(n);
        appIcon = NotificationService.iconFor(n);
        urgency = n.urgency;
        timeout = NotificationService.timeoutFor(n);
        buttons = NotificationService.buttonsFor(n);
    }

    Component.onCompleted: sync()

    Connections {
        target: root.n
        function onAppNameChanged() { root.sync(); }
        function onSummaryChanged() { root.sync(); }
        function onBodyChanged() { root.sync(); }
        function onImageChanged() { root.sync(); }
        function onAppIconChanged() { root.sync(); }
        function onUrgencyChanged() { root.sync(); }
        function onActionsChanged() { root.sync(); }
    }

    readonly property bool hasImage: imageSource !== "" && image.status === Image.Ready
    readonly property color accent: urgency === NotificationUrgency.Critical ? Theme.pink
        : urgency === NotificationUrgency.Low ? Theme.fgDim : Theme.blue

    width: ListView.view?.width ?? Theme.notification.width
    implicitHeight: Math.max(icon.height, copy.implicitHeight) + Theme.panel.padY * 2
    radius: Theme.radius
    color: Theme.surface
    border.width: 1
    border.color: Theme.alpha(accent, 0.3)

    Rectangle {
        x: 0
        y: Theme.radius
        width: 3
        height: parent.height - Theme.radius * 2
        radius: 1.5
        color: root.accent
    }

    Timer {
        running: root.timeout > 0 && !hover.hovered
        interval: root.timeout
        onTriggered: root.n?.expire()
    }

    HoverHandler {
        id: hover
    }

    StateLayer {
        tint: root.accent
        onClicked: if (root.n) NotificationService.activate(root.n)
    }

    StyledRect {
        id: icon

        x: Theme.panel.padX
        y: Theme.panel.padY
        width: 48
        height: 48
        radius: 10
        color: root.hasImage ? "transparent" : Theme.layer
        border.width: root.hasImage ? 0 : 1
        border.color: Theme.alpha(root.accent, 0.3)

        ClippingRectangle {
            anchors.fill: parent
            radius: parent.radius
            color: "transparent"
            visible: root.hasImage

            Image {
                id: image
                anchors.fill: parent
                source: root.imageSource
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }
        }

        IconImage {
            id: mainIcon
            anchors.centerIn: parent
            implicitSize: 30
            source: root.appIcon
            visible: !root.hasImage && root.appIcon !== "" && status === Image.Ready
        }

        StyledText {
            anchors.centerIn: parent
            visible: !root.hasImage && !mainIcon.visible
            text: "󰂚"
            font.pixelSize: 22
            color: root.accent
        }

        StyledRect {
            visible: root.hasImage && root.appIcon !== ""
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: -4
            width: 20
            height: 20
            radius: 10
            color: Theme.surface
            border.width: 1
            border.color: Theme.outline

            IconImage {
                anchors.centerIn: parent
                implicitSize: 14
                source: root.appIcon
            }
        }
    }

    Column {
        id: copy

        anchors.left: icon.right
        anchors.leftMargin: 12
        anchors.right: parent.right
        anchors.rightMargin: Theme.panel.padX
        y: Theme.panel.padY
        spacing: 3

        StyledText {
            width: parent.width
            text: root.appName.toUpperCase()
            elide: Text.ElideRight
            font.pixelSize: 10
            font.bold: true
            font.letterSpacing: 0.9
            color: Theme.fgDim
        }

        StyledText {
            width: parent.width
            text: root.summary
            elide: Text.ElideRight
            font.pixelSize: 13
            font.bold: true
        }

        StyledText {
            width: parent.width
            visible: text !== ""
            text: root.body
            textFormat: Text.StyledText
            wrapMode: Text.Wrap
            maximumLineCount: 4
            elide: Text.ElideRight
            color: Theme.alpha(Theme.fg, 0.88)
            onLinkActivated: link => Qt.openUrlExternally(link)
        }

        Row {
            visible: root.buttons.length > 0
            topPadding: 6
            spacing: 6

            Repeater {
                model: root.buttons

                ChipButton {
                    required property var modelData
                    text: modelData.text
                    onClicked: modelData.action?.invoke()
                }
            }
        }
    }
}
