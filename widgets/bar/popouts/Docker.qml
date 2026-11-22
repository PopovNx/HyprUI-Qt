import QtQuick
import Quickshell
import qs.components
import qs.services

PopoutPage {
    id: root

    implicitWidth: 340
    implicitHeight: Math.min(560, content.implicitHeight + 20)

    onCurrentChanged: if (current) DockerService.refresh()

    component Action: StyledRect {
        id: action

        property string icon: ""
        property color tint: Theme.fg

        signal clicked

        width: 22
        height: 22
        radius: 6
        color: Theme.layer

        StyledText {
            anchors.centerIn: parent
            text: action.icon
            font.pixelSize: 11
            color: action.tint
        }

        StateLayer {
            tint: action.tint
            onClicked: action.clicked()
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
                    text: "Docker"
                    font.pixelSize: 13
                    font.bold: true
                }

                StyledText {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: `${DockerService.activeContainers} / ${DockerService.containers.length} running`
                    font.pixelSize: 11
                    color: Theme.fgDim
                }
            }

            StyledText {
                visible: DockerService.containers.length === 0
                text: DockerService.available ? "No containers" : "Docker is not available"
                color: Theme.fgDim
            }

            Repeater {
                model: DockerService.stacks

                Column {
                    id: stack

                    required property var modelData
                    readonly property bool allRunning: modelData.running === modelData.containers.length

                    width: content.width
                    spacing: 2

                    Item {
                        id: header

                        width: parent.width
                        height: 24

                        HoverHandler {
                            id: headerHover
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: (stack.modelData.name || "standalone").toUpperCase()
                            font.pixelSize: 10
                            font.bold: true
                            font.letterSpacing: 0.8
                            color: Theme.pink
                        }

                        StyledText {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !stackActions.visible
                            text: `${stack.modelData.running}/${stack.modelData.containers.length}`
                            font.pixelSize: 10
                            font.bold: true
                            color: stack.allRunning ? Theme.fgDim : Theme.pink
                        }

                        Row {
                            id: stackActions

                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4
                            visible: headerHover.hovered && stack.modelData.name !== ""

                            Action {
                                icon: "󰑓"
                                tint: Theme.blue
                                onClicked: DockerService.actStack(stack.modelData, "restart")
                            }

                            Action {
                                visible: !stack.allRunning
                                icon: "󰐊"
                                tint: Theme.blue
                                onClicked: DockerService.actStack(stack.modelData, "start")
                            }

                            Action {
                                visible: stack.modelData.running > 0
                                icon: "󰓛"
                                tint: Theme.pink
                                onClicked: DockerService.actStack(stack.modelData, "stop")
                            }
                        }
                    }

                    Repeater {
                        model: stack.modelData.containers

                        StyledRect {
                            id: row

                            required property var modelData
                            readonly property string pending: DockerService.pending[modelData.id] ?? ""
                            readonly property string error: DockerService.errors[modelData.id] ?? ""
                            readonly property bool broken: DockerService.isBroken(modelData)

                            width: stack.width
                            height: 30
                            radius: 6
                            color: Theme.layer
                            border.width: 1
                            border.color: broken ? Theme.alpha(Theme.pink, 0.35) : "transparent"

                            HoverHandler {
                                id: rowHover
                            }

                            Rectangle {
                                id: dot
                                anchors.left: parent.left
                                anchors.leftMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                width: 7
                                height: 7
                                radius: 3.5
                                color: row.broken ? Theme.pink : row.modelData.running ? Theme.blue : Theme.alpha(Theme.fgDim, 0.6)

                                SequentialAnimation on opacity {
                                    running: row.pending !== ""
                                    loops: Animation.Infinite
                                    alwaysRunToEnd: true
                                    Anim { to: 0.2; duration: Theme.anim.slow }
                                    Anim { to: 1; duration: Theme.anim.slow }
                                }
                            }

                            StyledText {
                                anchors.left: dot.right
                                anchors.leftMargin: 9
                                anchors.right: rowHover.hovered ? actions.left : status.left
                                anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                text: row.modelData.service
                                elide: Text.ElideRight
                                color: row.modelData.running ? Theme.fg : Theme.fgDim
                            }

                            StyledText {
                                id: status

                                readonly property var pendingText: ({ start: "Starting…", stop: "Stopping…", restart: "Restarting…" })

                                anchors.right: parent.right
                                anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(implicitWidth, row.width * 0.55)
                                visible: !rowHover.hovered
                                horizontalAlignment: Text.AlignRight
                                elide: Text.ElideRight
                                text: row.pending ? status.pendingText[row.pending] : row.error || (row.modelData.health === "unhealthy" ? `unhealthy · ${row.modelData.status}` : row.modelData.status)
                                font.pixelSize: 10
                                color: row.error || row.broken ? Theme.pink : row.pending ? Theme.purple : Theme.fgDim
                            }

                            Row {
                                id: actions

                                anchors.right: parent.right
                                anchors.rightMargin: 4
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 4
                                visible: rowHover.hovered

                                Action {
                                    visible: row.modelData.running
                                    icon: "󰑓"
                                    tint: Theme.blue
                                    onClicked: DockerService.act(row.modelData, "restart")
                                }

                                Action {
                                    icon: row.modelData.running ? "󰓛" : "󰐊"
                                    tint: row.modelData.running ? Theme.pink : Theme.blue
                                    onClicked: DockerService.act(row.modelData, row.modelData.running ? "stop" : "start")
                                }

                                Action {
                                    icon: "󰈙"
                                    tint: Theme.purple
                                    onClicked: {
                                        DockerService.openLogs(row.modelData);
                                        BarService.close();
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
