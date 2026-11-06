import QtQuick
import qs.components
import qs.services

PopoutPage {
    id: root

    implicitWidth: 340
    implicitHeight: Math.min(760, content.implicitHeight + 20)

    onCurrentChanged: if (current) GfxService.refresh()

    function tempColor(t: var): color {
        if (t === null || t === undefined || t < 0)
            return Theme.fgDim;
        return t >= 85 ? Theme.pink : t >= 65 ? Theme.purple : Theme.blue;
    }

    function loadColor(fraction: real): color {
        return fraction >= 0.9 ? Theme.pink : fraction >= 0.7 ? Theme.purple : Theme.blue;
    }

    component InfoLine: Item {
        id: line

        property string label: ""
        property string value: ""
        property color accent: Theme.fg

        width: parent?.width ?? 0
        implicitHeight: Math.max(labelText.implicitHeight, valueText.implicitHeight)

        StyledText {
            id: labelText
            text: line.label
            font.pixelSize: 10
            font.bold: true
            font.letterSpacing: 0.6
            color: Theme.fgDim
        }

        StyledText {
            id: valueText
            anchors.left: labelText.right
            anchors.leftMargin: 12
            anchors.right: parent.right
            horizontalAlignment: Text.AlignRight
            wrapMode: Text.Wrap
            text: line.value
            font.pixelSize: 11
            color: line.accent
        }
    }

    component Section: StyledRect {
        id: section

        property string icon: ""
        property string title: ""
        property string subtitle: ""
        property var temp: null
        default property alias body: inner.data

        width: content.width
        height: column.implicitHeight + 24
        radius: 10
        color: Theme.layer

        Column {
            id: column

            x: 12
            y: 12
            width: parent.width - 24
            spacing: 10

            Item {
                width: parent.width
                height: 24

                StyledRect {
                    id: glyph
                    width: 24
                    height: 24
                    radius: 7
                    color: Theme.accentFill

                    StyledText {
                        anchors.centerIn: parent
                        text: section.icon
                        font.pixelSize: 13
                        color: Theme.blue
                    }
                }

                StyledText {
                    anchors.left: glyph.right
                    anchors.leftMargin: 10
                    anchors.right: badge.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: section.subtitle ? `${section.title}  ·  ${section.subtitle}` : section.title
                    elide: Text.ElideRight
                    font.pixelSize: 12
                    font.bold: true
                }

                StyledRect {
                    id: badge

                    readonly property string text: SystemStatsService.formatTemp(section.temp)
                    readonly property color accent: root.tempColor(section.temp)

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: text.length > 0
                    width: visible ? badgeText.implicitWidth + 16 : 0
                    height: 20
                    radius: 10
                    color: Theme.alpha(accent, 0.14)
                    border.width: 1
                    border.color: Theme.alpha(accent, 0.4)

                    StyledText {
                        id: badgeText
                        anchors.centerIn: parent
                        text: `󰔏 ${badge.text}`
                        font.pixelSize: 10
                        font.bold: true
                        color: badge.accent
                    }
                }
            }

            Column {
                id: inner
                width: parent.width
                spacing: 8
            }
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
            spacing: 8

            Item {
                width: parent.width
                height: 24

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "System"
                    font.pixelSize: 13
                    font.bold: true
                }

                StyledRect {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: monitorText.implicitWidth + 20
                    height: 24
                    radius: 7
                    color: Theme.layer
                    border.width: 1
                    border.color: Theme.outline

                    StyledText {
                        id: monitorText
                        anchors.centerIn: parent
                        text: "MISSION CENTER  󰏌"
                        font.pixelSize: 10
                        font.bold: true
                        font.letterSpacing: 0.5
                    }

                    StateLayer {
                        tint: Theme.purple
                        onClicked: {
                            SystemStatsService.openMonitor();
                            BarService.close();
                        }
                    }
                }
            }

            Section {
                icon: "󰍛"
                title: "CPU"
                temp: SystemStatsService.cpuTemp

                Meter {
                    width: parent.width
                    label: "LOAD"
                    value: `${SystemStatsService.cpuUsage}%`
                    fraction: SystemStatsService.cpuUsage / 100
                    accent: root.loadColor(fraction)
                }
            }

            Repeater {
                model: SystemStatsService.gpus

                Section {
                    id: gpuSection

                    required property var modelData

                    icon: "󰢮"
                    title: modelData.name

                    subtitle: modelData.power !== undefined ? SystemStatsService.powerText(modelData.power)
                        : modelData.powerW !== null && modelData.powerW !== undefined ? `${Math.round(modelData.powerW)} W` : ""
                    temp: modelData.temp

                    Meter {
                        width: parent.width
                        visible: gpuSection.modelData.usage !== null
                        label: "LOAD"
                        value: `${gpuSection.modelData.usage ?? 0}%`
                        fraction: (gpuSection.modelData.usage ?? 0) / 100
                        accent: root.loadColor(fraction)
                    }

                    Column {
                        width: parent.width
                        visible: gpuSection.modelData.power !== undefined && GfxService.available
                        spacing: 4

                        InfoLine {
                            label: "MODE"
                            value: GfxService.mode + (GfxService.pendingMode ? ` → ${GfxService.pendingMode}` : "")
                        }
                        InfoLine {
                            visible: GfxService.action !== ""
                            label: "TO DO"
                            value: GfxService.action
                            accent: Theme.pink
                        }
                        InfoLine {
                            label: "USED BY"
                            value: GfxService.users.length > 0 ? GfxService.users.join(", ") : "nothing"
                        }
                    }

                    Meter {
                        width: parent.width
                        visible: !!gpuSection.modelData.vramTotal
                        label: "VRAM"
                        value: `${SystemStatsService.formatSize(gpuSection.modelData.vramUsed ?? 0)} / ${SystemStatsService.formatSize(gpuSection.modelData.vramTotal ?? 0)}`
                        fraction: gpuSection.modelData.vramTotal ? (gpuSection.modelData.vramUsed ?? 0) / gpuSection.modelData.vramTotal : 0
                        accent: Theme.purple
                    }
                }
            }

            Section {
                icon: "󰾆"
                title: "Memory"

                Meter {
                    width: parent.width
                    label: "RAM"
                    value: `${SystemStatsService.formatSize((SystemStatsService.ram.usedKiB ?? 0) * 1024)} / ${SystemStatsService.formatSize((SystemStatsService.ram.totalKiB ?? 0) * 1024)}`
                    fraction: SystemStatsService.ramUsage / 100
                    accent: root.loadColor(fraction)
                }

                Meter {
                    width: parent.width
                    visible: (SystemStatsService.ram.swapTotalKiB ?? 0) > 0
                    label: "SWAP"
                    value: `${SystemStatsService.formatSize((SystemStatsService.ram.swapUsedKiB ?? 0) * 1024)} / ${SystemStatsService.formatSize((SystemStatsService.ram.swapTotalKiB ?? 0) * 1024)}`
                    fraction: (SystemStatsService.ram.swapTotalKiB ?? 0) > 0 ? SystemStatsService.ram.swapUsedKiB / SystemStatsService.ram.swapTotalKiB : 0
                    accent: Theme.purple
                }
            }

            Section {
                icon: "󰋊"
                title: "Storage"

                temp: SystemStatsService.disks.reduce((m, d) => Math.max(m, d.temp ?? -1), -1)

                Repeater {
                    model: SystemStatsService.disks

                    Meter {
                        required property var modelData

                        width: parent.width
                        label: modelData.mount + (modelData.temp ? `  ·  ${Math.round(modelData.temp)}°` : "")
                        value: `${SystemStatsService.formatSize(modelData.used)} / ${SystemStatsService.formatSize(modelData.total)}`
                        fraction: modelData.total > 0 ? modelData.used / modelData.total : 0
                        accent: root.loadColor(fraction)
                    }
                }
            }
        }
    }
}
