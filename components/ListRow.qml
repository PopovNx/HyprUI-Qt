import QtQuick
import qs.services

StyledRect {
    id: root

    property string icon: ""
    property string title: ""
    property string titleSuffix: ""
    property string meta: ""
    property bool active: false
    property bool busy: false

    property bool actionable: true
    property string actionText: active ? "Disconnect" : "Connect"
    property string busyText: active ? "Disconnecting" : "Connecting"

    signal actionClicked

    property bool clickable: false
    signal clicked

    property bool requested: false
    property bool failed: false

    property string failReason: ""
    property bool _wasActive: false
    property bool _busySeen: false
    readonly property bool pending: busy || requested

    function _request(): void {
        _wasActive = active;
        _busySeen = busy;
        failed = false;
        requested = true;
        requestTimeout.restart();
        actionClicked();
    }

    function _settle(): void {
        if (!requested || busy)
            return;
        if (active !== _wasActive)
            _finish(false);
        else if (_busySeen)
            _finish(true);
    }

    function _finish(fail: bool): void {
        requested = false;
        _busySeen = false;
        requestTimeout.stop();
        failed = fail;
        if (fail)
            failedTimer.restart();
    }

    onBusyChanged: busy ? _busySeen = true : settleDelay.restart()
    onActiveChanged: Qt.callLater(_settle)
    onFailReasonChanged: if (failReason && requested) _finish(true)

    Timer {
        id: settleDelay
        interval: 500
        onTriggered: root._settle()
    }

    Timer {
        id: requestTimeout
        interval: 20000
        onTriggered: root.busy ? root.requested = false : root._finish(true)
    }

    Timer {
        id: failedTimer
        interval: 4000
        onTriggered: root.failed = false
    }

    readonly property color accent: pending ? Theme.purple : Theme.blue

    implicitHeight: 42
    radius: 10
    color: pending || active ? Theme.alpha(accent, 0.14) : hover.hovered ? Theme.layer : "transparent"
    border.width: 1
    border.color: pending || active ? Theme.alpha(accent, 0.34) : "transparent"

    HoverHandler {
        id: hover
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.clickable
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }

    Rectangle {
        id: iconBox
        anchors.left: parent.left
        anchors.leftMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        width: 30
        height: 28
        radius: 8
        color: Theme.layer

        StyledText {
            anchors.centerIn: parent
            text: root.icon
            font.pixelSize: 16
            color: root.active ? Theme.blue : Theme.alpha(Theme.fg, 0.88)
        }
    }

    Column {
        anchors.left: iconBox.right
        anchors.leftMargin: 10
        anchors.right: root.actionable ? action.left : parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1

        StyledText {
            width: parent.width
            text: root.titleSuffix ? `${root.title}  ${root.titleSuffix}` : root.title
            elide: Text.ElideRight
            font.pixelSize: 13
            font.bold: true
            color: Theme.fg
        }

        StyledText {
            width: parent.width
            visible: text.length > 0
            text: root.failed ? (root.failReason ? `Failed: ${root.failReason}` : "Failed") : root.meta
            elide: Text.ElideRight
            font.pixelSize: 11
            font.letterSpacing: 0.4
            color: root.failed ? Theme.pink : Theme.fgDim
        }
    }

    ActionPill {
        id: action
        visible: root.actionable
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        text: root.pending ? root.busyText : root.actionText
        isConnected: root.active
        busy: root.pending
        onClicked: root._request()
    }
}
