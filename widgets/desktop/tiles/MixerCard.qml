import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Pipewire
import qs.services
import qs.components

PanelCard {
    id: root

    property int activeTab: 0
    readonly property bool output: activeTab === 0
    readonly property PwNode device: output ? AudioService.sink : AudioService.source
    readonly property var devices: output ? AudioService.sinks : AudioService.sources
    readonly property var streams: output ? AudioService.playback : AudioService.recording
    property bool picking: false

    readonly property int rowHeight: 50
    readonly property int maxRows: 4

    onActiveTabChanged: picking = false
    spacing: 12

    component VolumeRow: Item {
        id: row

        required property PwNode node
        property string name: ""
        property string detail: ""
        property string iconPath: ""
        property string glyph: "󰎆"
        property bool big: false
        property color accent: Theme.blue

        readonly property real volume: node?.audio?.volume ?? 0
        readonly property bool muted: node?.audio?.muted ?? false

        width: parent ? parent.width : 0
        height: root.rowHeight

        StyledRect {
            id: tile

            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: row.big ? 38 : 34
            height: width
            radius: 10
            color: row.muted ? Theme.layer : Theme.alpha(row.accent, 0.14)
            border.width: 1
            border.color: row.muted ? Theme.outline : Theme.alpha(row.accent, 0.35)

            IconImage {
                anchors.centerIn: parent
                visible: row.iconPath !== ""
                implicitSize: row.big ? 22 : 20
                source: row.iconPath
                opacity: row.muted ? 0.45 : 1

                Behavior on opacity { Anim { duration: Theme.anim.fast } }
            }

            StyledText {
                anchors.centerIn: parent
                visible: row.iconPath === ""
                text: row.glyph
                font.pixelSize: row.big ? 18 : 16
                color: row.muted ? Theme.fgDim : row.accent
            }
        }

        Item {
            anchors.left: tile.right
            anchors.leftMargin: 12
            anchors.right: trailing.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            height: 36

            StyledText {
                id: percent
                anchors.right: parent.right
                anchors.top: parent.top
                text: row.muted ? "MUTED" : `${Math.round(row.volume * 100)}%`
                font.pixelSize: 10
                font.bold: true
                font.letterSpacing: 0.4
                color: row.muted ? Theme.pink : Theme.fgDim
            }

            StyledText {
                anchors.left: parent.left
                anchors.right: percent.left
                anchors.rightMargin: 8
                anchors.top: parent.top
                text: row.detail ? `${row.name}  <font color="${Theme.fgDim}">${row.detail.replace(/&/g, "&amp;").replace(/</g, "&lt;")}</font>` : row.name
                textFormat: Text.StyledText
                elide: Text.ElideRight
                font.pixelSize: row.big ? 13 : 12
                font.bold: true
            }

            VolumeSlider {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                value: row.volume
                muted: row.muted
                accent: row.accent
                onMoved: value => AudioService.setVolume(row.node, value)
            }
        }

        Row {
            id: trailing

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            IconButton {
                icon: row.muted ? (root.output ? "󰝟" : "󰍭") : (root.output ? "󰕾" : "󰍬")
                iconColor: row.muted ? Theme.pink : Theme.fgDim
                bgNormal: row.muted ? Theme.alpha(Theme.pink, 0.12) : "transparent"
                onClicked: AudioService.setMuted(row.node, !row.muted)
            }
        }
    }

    Column {
        width: parent.width
        spacing: 6

        Item {
            width: parent.width
            height: root.rowHeight

            VolumeRow {
                id: deviceRow
                anchors.left: parent.left
                anchors.right: pickButton.left
                anchors.rightMargin: 2
                width: undefined
                node: root.device
                big: true
                name: root.device ? AudioService.deviceName(root.device) : "No device"
                glyph: root.output ? "󰓃" : "󰍬"
                accent: Theme.purple
            }

            IconButton {
                id: pickButton
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                visible: root.devices.length > 1
                width: visible ? 28 : 0
                icon: root.picking ? "󰅃" : "󰅀"
                iconColor: root.picking ? Theme.blue : Theme.fgDim
                bgNormal: root.picking ? Theme.accentFill : "transparent"
                onClicked: root.picking = !root.picking
            }
        }

        Column {
            width: parent.width
            spacing: 3
            visible: height > 0
            height: root.picking ? implicitHeight : 0
            clip: true

            Behavior on height { Anim { duration: Theme.anim.normal } }

            Repeater {
                model: root.devices

                StyledRect {
                    id: deviceOption

                    required property PwNode modelData
                    readonly property bool current: modelData === root.device

                    width: parent.width
                    height: 30
                    radius: 8
                    color: current ? Theme.accentFill : Theme.layer
                    border.width: 1
                    border.color: current ? Theme.accentOutline : "transparent"

                    Rectangle {
                        id: radio
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        width: 10
                        height: 10
                        radius: 5
                        color: deviceOption.current ? Theme.blue : "transparent"
                        border.width: 2
                        border.color: deviceOption.current ? Theme.blue : Theme.fgDim
                    }

                    StyledText {
                        anchors.left: radio.right
                        anchors.leftMargin: 10
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: AudioService.deviceName(deviceOption.modelData)
                        elide: Text.ElideRight
                        font.pixelSize: 11
                        color: deviceOption.current ? Theme.fg : Theme.fgDim
                    }

                    StateLayer {
                        disabled: deviceOption.current
                        onClicked: {
                            AudioService.setDefault(deviceOption.modelData);
                            root.picking = false;
                        }
                    }
                }
            }
        }
    }

    Item {
        width: parent.width
        height: 14

        StyledText {
            id: appsLabel
            anchors.verticalCenter: parent.verticalCenter
            text: root.output ? "APPS" : "APPS USING THE MICROPHONE"
            font.pixelSize: 10
            font.bold: true
            font.letterSpacing: 0.9
            color: Theme.pink
        }

        Rectangle {
            anchors.left: appsLabel.right
            anchors.leftMargin: 10
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: 1
            color: Theme.divider
        }
    }

    Item {
        width: parent.width
        height: root.streams.length === 0 ? 34 : Math.min(root.streams.length, root.maxRows) * root.rowHeight + Math.max(0, Math.min(root.streams.length, root.maxRows) - 1) * 2

        Behavior on height { Anim { duration: Theme.anim.normal } }

        StyledText {
            anchors.centerIn: parent
            visible: root.streams.length === 0
            text: root.output ? "Nothing is playing" : "No app is listening"
            font.pixelSize: 12
            color: Theme.fgDim
        }

        ListView {
            id: list

            anchors.fill: parent
            clip: true
            spacing: 2
            boundsBehavior: Flickable.StopAtBounds
            model: ScriptModel {
                values: root.streams
            }

            add: Transition {
                Anim { property: "opacity"; from: 0; to: 1 }
            }
            displaced: Transition {
                Anim { property: "y" }
            }

            delegate: VolumeRow {
                id: streamRow

                required property PwNode modelData
                readonly property var info: modelData.ready ? AudioService.describeStream(modelData) : ({ name: modelData.name, title: "", icon: "" })

                width: ListView.view.width
                node: modelData
                name: info.name
                detail: info.title
                iconPath: info.icon
                accent: root.output ? Theme.blue : Theme.pink
            }
        }
    }

    Row {
        id: tabBar

        width: parent.width
        spacing: 6

        TabButton {
            width: (tabBar.width - tabBar.spacing) / 2
            icon: "󰕾"
            text: `Output (${AudioService.playback.length})`
            selected: root.activeTab === 0
            onClicked: root.activeTab = 0
        }

        TabButton {
            width: (tabBar.width - tabBar.spacing) / 2
            icon: "󰍬"
            text: `Input (${AudioService.recording.length})`
            selected: root.activeTab === 1
            onClicked: root.activeTab = 1
        }
    }
}
