import QtQuick
import qs.components
import qs.services
import qs.widgets.bar.sections

Item {
    id: root

    property string screenName: ""

    readonly property real leftMargin: 12
    readonly property real rightMargin: 8
    readonly property real sectionGap: 16
    readonly property real comfortPad: 48
    readonly property real minLeftWidth: 120

    readonly property real rightLimit: Math.max(leftMargin, width - rightMargin - right.implicitWidth - sectionGap)
    readonly property real leftMin: left.naturalWidth > 0 ? Math.min(left.naturalWidth, minLeftWidth) : 0
    readonly property real minCenterLeft: leftMargin + (leftMin > 0 ? leftMin + sectionGap : 0)
    readonly property real maxCenterWidth: Math.max(0, rightLimit - minCenterLeft)

    readonly property real centerX: {
        const cw = center.implicitWidth;
        const idealLeft = leftMargin + (left.naturalWidth > 0 ? left.naturalWidth + sectionGap : 0);
        const usableLeft = Math.min(idealLeft, Math.max(minCenterLeft, rightLimit - cw));
        const room = Math.max(0, rightLimit - usableLeft - cw);
        const pad = Math.min(comfortPad, room / 2);
        const barCenter = (width - cw) / 2;
        return Math.round(Math.max(usableLeft + pad, Math.min(barCenter, rightLimit - cw - pad)));
    }

    property bool _animateCenter: false
    onWidthChanged: {
        if (!_animateCenter && width > 0)
            Qt.callLater(() => _animateCenter = true);
    }

    MouseArea {
        anchors.fill: parent
        onClicked: BarService.close()
    }

    LeftSection {
        id: left
        anchors.left: parent.left
        anchors.leftMargin: root.leftMargin
        anchors.verticalCenter: parent.verticalCenter
        maxWidth: root.width <= 0
            ? -1
            : (center.visible && center.implicitWidth > 0
                ? Math.max(0, center.x - root.leftMargin - root.sectionGap)
                : Math.max(0, root.rightLimit - root.leftMargin))
    }

    CenterSection {
        id: center
        maxWidth: root.width > 0 ? root.maxCenterWidth : -1
        x: root.centerX
        anchors.verticalCenter: parent.verticalCenter

        Behavior on x {
            enabled: root._animateCenter
            Anim {}
        }
    }

    RightSection {
        id: right
        anchors.right: parent.right
        anchors.rightMargin: root.rightMargin
        anchors.verticalCenter: parent.verticalCenter
    }
}
