import QtQuick
import QtQuick.Shapes
import Quickshell
import qs.components
import qs.services
import "popouts"

Item {
    id: root

    property ShellScreen screen: null
    readonly property alias drawer: drawer
    readonly property int barH: Theme.barHeight
    readonly property int r: Theme.radius
    readonly property bool open: BarService.isOpenOn(root.screen)

    property string shown: ""
    readonly property Item page: ({ tray: tray, clock: calendar, docker: docker, claude: claude, rec: recording, vm: vm, sys: system, secret: secret, battery: battery })[shown] ?? null

    readonly property real targetW: page?.implicitWidth ?? 0
    readonly property real targetH: open && page ? page.implicitHeight : 0
    readonly property real anchorX: BarService.anchorX < 0 ? width / 2 : BarService.anchorX
    readonly property real targetX: Math.max(r * 2, Math.min(width - r * 2 - targetW, anchorX - targetW / 2))

    property bool morph: false
    property real dx: targetX
    property real dw: targetW
    property real dh: 0

    Behavior on dx { enabled: root.morph; Anim { duration: Theme.anim.slow; easing.bezierCurve: Theme.anim.emphasized } }
    Behavior on dw { enabled: root.morph; Anim { duration: Theme.anim.slow; easing.bezierCurve: Theme.anim.emphasized } }

    onTargetHChanged: {
        const retract = targetH < dh && !open;
        heightAnim.stop();
        heightAnim.to = targetH;
        heightAnim.duration = retract ? Theme.anim.normal : Theme.anim.slow;
        heightAnim.easing.bezierCurve = retract ? Theme.anim.emphasizedAccel : Theme.anim.emphasizedDecel;
        heightAnim.start();
    }

    Anim {
        id: heightAnim
        target: root
        property: "dh"
        onFinished: if (!root.open) {
            root.morph = false;
            root.shown = "";
        }
    }

    function _syncShown(): void {
        if (!root.open)
            return;
        const fromClosed = root.dh < 1;
        if (fromClosed)
            root.morph = false;
        root.shown = BarService.current;
        if (fromClosed)
            Qt.callLater(() => root.morph = true);
    }

    onOpenChanged: _syncShown()

    Connections {
        target: BarService
        function onCurrentChanged() { root._syncShown(); }
    }

    function outline(closed: bool): string {
        const W = width, B = barH;
        let d = closed ? `M 0 0 L ${W} 0 L ${W} ${B + r} ` : `M ${W} ${B + r} `;
        d += `A ${r} ${r} 0 0 0 ${W - r} ${B} `;
        if (dh >= 1) {
            const k = Math.min(r, dh / 2), L = dx, R = dx + dw, Y = B + dh;
            d += `L ${R + k} ${B} A ${k} ${k} 0 0 0 ${R} ${B + k} `;
            d += `L ${R} ${Y - k} A ${k} ${k} 0 0 1 ${R - k} ${Y} `;
            d += `L ${L + k} ${Y} A ${k} ${k} 0 0 1 ${L} ${Y - k} `;
            d += `L ${L} ${B + k} A ${k} ${k} 0 0 0 ${L - k} ${B} `;
        }
        d += `L ${r} ${B} A ${r} ${r} 0 0 0 0 ${B + r}`;
        return closed ? d + " Z" : d;
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: -1
            fillColor: Theme.surface
            PathSvg { path: root.outline(true) }
        }

        ShapePath {
            strokeWidth: 1
            strokeColor: Theme.outline
            fillColor: "transparent"
            PathSvg { path: root.outline(false) }
        }
    }

    Item {
        id: drawer

        x: root.dx
        y: root.barH
        width: root.dw
        height: root.dh
        clip: true

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
        }

        TrayMenu {
            id: tray
            current: root.shown === "tray"
        }

        Calendar {
            id: calendar
            current: root.shown === "clock"
        }

        Docker {
            id: docker
            current: root.shown === "docker"
        }

        Claude {
            id: claude
            current: root.shown === "claude"
        }

        Recording {
            id: recording
            current: root.shown === "rec"
        }

        Vm {
            id: vm
            current: root.shown === "vm"
        }

        System {
            id: system
            current: root.shown === "sys"
        }

        Secret {
            id: secret
            current: root.shown === "secret"
        }

        Battery {
            id: battery
            current: root.shown === "battery"
        }
    }
}
