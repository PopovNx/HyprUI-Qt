import QtQuick
import qs.components
import qs.services

PopoutPage {
    id: root

    implicitWidth: 340
    implicitHeight: Math.min(560, content.implicitHeight + 20)

    Binding {
        target: VmService
        property: "live"
        value: root.current
    }

    readonly property var pendingText: ({
            start: "Starting",
            shutdown: "Shutting down",
            reboot: "Rebooting",
            destroy: "Stopping",
            suspend: "Pausing",
            resume: "Resuming"
        })

    function stateColor(state: string): color {
        switch (state) {
        case "running":
            return Theme.blue;
        case "paused":
        case "suspended":
        case "shutting down":
            return Theme.purple;
        case "crashed":
            return Theme.pink;
        default:
            return Theme.alpha(Theme.fgDim, 0.6);
        }
    }

    function gib(kib: real): string {
        const g = kib / 1048576;
        return g >= 10 ? g.toFixed(0) : g.toFixed(1);
    }

    component VmButton: StyledRect {
        id: button

        property string text: ""
        property string kind: "normal"
        readonly property color accent: kind === "primary" ? Theme.blue : kind === "danger" ? Theme.pink : Theme.purple

        signal clicked

        implicitWidth: label.implicitWidth + 20
        implicitHeight: 24
        radius: 7
        opacity: enabled ? 1 : 0.4
        color: kind === "normal" ? Theme.layer : Theme.alpha(accent, 0.14)
        border.width: 1
        border.color: kind === "normal" ? Theme.outline : Theme.alpha(accent, 0.45)

        Behavior on opacity { Anim { duration: Theme.anim.fast } }

        StyledText {
            id: label
            anchors.centerIn: parent
            text: button.text.toUpperCase()
            font.pixelSize: 10
            font.bold: true
            font.letterSpacing: 0.5
            color: button.kind === "normal" ? Theme.fg : button.accent
        }

        StateLayer {
            tint: button.accent
            disabled: !button.enabled
            onClicked: button.clicked()
        }
    }

    Flickable {
        anchors.fill: parent
        anchors.margins: 10
        contentHeight: content.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: content
            width: parent.width
            spacing: 10

            Item {
                width: parent.width
                height: title.implicitHeight

                StyledText {
                    id: title
                    text: "Virtual machines"
                    font.pixelSize: 13
                    font.bold: true
                }

                StyledText {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: `${VmService.running.length} / ${VmService.domains.length} running`
                    font.pixelSize: 11
                    color: Theme.fgDim
                }
            }

            StyledText {
                visible: !VmService.available
                text: "libvirt is not available"
                color: Theme.fgDim
            }

            Repeater {
                model: VmService.domains

                StyledRect {
                    id: card

                    required property var modelData
                    readonly property string pending: VmService.pending[modelData.name] ?? ""
                    readonly property string error: VmService.errors[modelData.name] ?? ""
                    readonly property bool busy: pending !== ""
                    readonly property bool paused: modelData.state === "paused" || modelData.state === "suspended"
                    property bool confirmOff: false

                    width: content.width
                    height: body.implicitHeight + 24
                    radius: 10
                    color: Theme.layer
                    border.width: 1
                    border.color: modelData.running ? Theme.alpha(Theme.blue, 0.3) : "transparent"

                    Timer {
                        id: confirmTimer
                        interval: 3000
                        onTriggered: card.confirmOff = false
                    }

                    Column {
                        id: body

                        x: 12
                        y: 12
                        width: parent.width - 24
                        spacing: 10

                        Item {
                            width: parent.width
                            height: 20

                            Rectangle {
                                id: dot
                                anchors.verticalCenter: parent.verticalCenter
                                width: 8
                                height: 8
                                radius: 4
                                color: root.stateColor(card.modelData.state)

                                SequentialAnimation on opacity {
                                    running: card.busy
                                    loops: Animation.Infinite
                                    alwaysRunToEnd: true
                                    Anim { to: 0.25; duration: Theme.anim.slow }
                                    Anim { to: 1; duration: Theme.anim.slow }
                                }
                            }

                            StyledText {
                                anchors.left: dot.right
                                anchors.leftMargin: 9
                                anchors.right: stateText.left
                                anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                text: card.modelData.name
                                elide: Text.ElideRight
                                font.pixelSize: 13
                                font.bold: true
                                color: card.modelData.running ? Theme.fg : Theme.fgDim
                            }

                            StyledText {
                                id: stateText
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                text: (card.busy ? `${root.pendingText[card.pending] ?? card.pending}…` : card.modelData.state).toUpperCase()
                                font.pixelSize: 10
                                font.bold: true
                                font.letterSpacing: 0.6
                                color: card.busy ? Theme.purple : root.stateColor(card.modelData.state)
                            }
                        }

                        Row {
                            visible: card.modelData.running
                            width: parent.width
                            spacing: 14

                            Meter {
                                width: (parent.width - parent.spacing) / 2
                                label: `CPU · ${card.modelData.vcpus}`
                                value: card.modelData.cpu < 0 ? "…" : `${Math.round(card.modelData.cpu)}%`
                                fraction: Math.max(0, card.modelData.cpu) / 100
                                accent: card.modelData.cpu > 85 ? Theme.pink : Theme.blue
                            }

                            Meter {
                                width: (parent.width - parent.spacing) / 2
                                label: "RAM"
                                value: `${root.gib(card.modelData.rssKiB)} / ${root.gib(card.modelData.memKiB)} GiB`
                                fraction: card.modelData.memKiB > 0 ? card.modelData.rssKiB / card.modelData.memKiB : 0
                                accent: Theme.purple
                            }
                        }

                        StyledText {
                            visible: !card.modelData.running
                            text: `${card.modelData.vcpus} vCPU  ·  ${root.gib(card.modelData.memKiB)} GiB`
                            font.pixelSize: 11
                            color: Theme.fgDim
                        }

                        StyledText {
                            width: parent.width
                            visible: card.error.length > 0
                            text: card.error
                            wrapMode: Text.Wrap
                            font.pixelSize: 11
                            color: Theme.pink
                        }

                        Flow {
                            width: parent.width
                            spacing: 6

                            VmButton {
                                visible: !card.modelData.running && !card.paused
                                kind: "primary"
                                text: "Start"
                                enabled: !card.busy
                                onClicked: VmService.act(card.modelData.name, "start")
                            }

                            VmButton {
                                visible: card.paused
                                kind: "primary"
                                text: "Resume"
                                enabled: !card.busy
                                onClicked: VmService.act(card.modelData.name, "resume")
                            }

                            VmButton {
                                visible: card.modelData.running
                                kind: "primary"
                                text: "Console"
                                onClicked: {
                                    VmService.openConsole(card.modelData.name);
                                    BarService.close();
                                }
                            }

                            VmButton {
                                visible: card.modelData.running
                                text: "Pause"
                                enabled: !card.busy
                                onClicked: VmService.act(card.modelData.name, "suspend")
                            }

                            VmButton {
                                visible: card.modelData.running
                                text: "Reboot"
                                enabled: !card.busy
                                onClicked: VmService.act(card.modelData.name, "reboot")
                            }

                            VmButton {
                                visible: card.modelData.running
                                text: "Shut down"
                                enabled: !card.busy
                                onClicked: VmService.act(card.modelData.name, "shutdown")
                            }

                            VmButton {
                                visible: card.modelData.running || card.paused
                                kind: "danger"
                                text: card.confirmOff ? "Sure?" : "Off"
                                onClicked: {
                                    if (card.confirmOff) {
                                        card.confirmOff = false;
                                        VmService.act(card.modelData.name, "destroy");
                                    } else {
                                        card.confirmOff = true;
                                        confirmTimer.restart();
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
