import QtQuick
import Quickshell
import qs.components
import qs.services

PanelCard {
    id: root

    readonly property var problems: HealthService.problems
    readonly property bool ok: problems.length === 0

    spacing: 10

    PanelHeader {
        width: parent.width
        icon: root.ok ? "󰄬" : "󰀦"
        iconColor: root.ok ? Theme.blue : HealthService.errorCount > 0 ? Theme.pink : Theme.purple
        title: "Health"
        subtitle: root.ok ? "All systems normal"
            : HealthService.errorCount > 0 ? `${HealthService.errorCount} error${HealthService.errorCount > 1 ? "s" : ""}, ${root.problems.length - HealthService.errorCount} warning${root.problems.length - HealthService.errorCount === 1 ? "" : "s"}`
            : `${root.problems.length} warning${root.problems.length > 1 ? "s" : ""}`

        ChipButton {
            interactive: false
            text: root.ok ? "OK" : `${root.problems.length}`
            active: root.ok
        }
    }

    Column {
        width: parent.width
        spacing: 6
        visible: !root.ok

        Repeater {
            model: ScriptModel {
                values: root.problems
                objectProp: "key"
            }

            StyledRect {
                id: row

                required property var modelData
                readonly property bool isError: modelData.severity === "error"
                readonly property color accent: isError ? Theme.pink : Theme.purple
                readonly property string pending: HealthService.pending[modelData.key] ?? ""
                readonly property string error: HealthService.errors[modelData.key] ?? ""

                width: parent.width
                height: body.implicitHeight + 20
                radius: 10
                color: Theme.alpha(accent, 0.08)
                border.width: 1
                border.color: Theme.alpha(accent, 0.3)

                StyledRect {
                    id: tile
                    x: 10
                    y: 10
                    width: 30
                    height: 30
                    radius: 9
                    color: Theme.alpha(row.accent, 0.16)

                    StyledText {
                        anchors.centerIn: parent
                        text: row.modelData.icon
                        font.pixelSize: 15
                        color: row.accent
                    }
                }

                Column {
                    id: body

                    anchors.left: tile.right
                    anchors.leftMargin: 10
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    y: 10
                    spacing: 6

                    StyledText {
                        width: parent.width
                        text: row.modelData.title
                        elide: Text.ElideRight
                        font.pixelSize: 12
                        font.bold: true
                    }

                    StyledText {
                        width: parent.width
                        visible: text.length > 0
                        text: row.error || row.modelData.detail
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        font.pixelSize: 11
                        color: row.error ? Theme.pink : Theme.fgDim
                    }

                    Row {
                        visible: actionRepeater.count > 0
                        spacing: 6

                        Repeater {
                            id: actionRepeater

                            model: ScriptModel {
                                values: HealthService.actionsFor(row.modelData.kind ?? "")
                            }

                            StyledRect {
                                id: chip

                                required property string modelData

                                width: label.implicitWidth + 18
                                height: 22
                                radius: 7
                                color: Theme.layer
                                border.width: 1
                                border.color: Theme.outline
                                opacity: row.pending ? 0.5 : 1

                                StyledText {
                                    id: label
                                    anchors.centerIn: parent
                                    text: (row.pending && chip.modelData.toLowerCase() === row.pending ? `${chip.modelData}…` : chip.modelData).toUpperCase()
                                    font.pixelSize: 10
                                    font.bold: true
                                    font.letterSpacing: 0.5
                                }

                                StateLayer {
                                    tint: row.accent
                                    disabled: row.pending !== ""
                                    onClicked: HealthService.run(row.modelData, chip.modelData)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
