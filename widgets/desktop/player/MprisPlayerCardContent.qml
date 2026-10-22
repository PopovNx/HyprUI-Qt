import QtQuick
import Quickshell.Services.Mpris
import qs.services
import qs.components

PanelCard {
    id: root

    readonly property MprisPlayer player: Mpris.players.values.find(p => p.playbackState === MprisPlaybackState.Playing) ?? Mpris.players.values[0] ?? null
    readonly property bool playing: player?.playbackState === MprisPlaybackState.Playing

    visible: Config.desktop.player && player !== null

    AudioVisualizer {
        width: parent.width
    }

    Item {
        width: parent.width
        height: 64

        StyledRect {
            id: art
            width: 64
            height: 64
            radius: 10
            color: Theme.layer
            border.width: 1
            border.color: Theme.outline
            clip: true

            Image {
                id: cover
                anchors.fill: parent
                source: root.player?.trackArtUrl ?? ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                visible: status === Image.Ready
            }

            StyledText {
                anchors.centerIn: parent
                visible: !cover.visible
                text: "󰝚"
                font.pixelSize: 26
                color: Theme.fgDim
            }
        }

        Column {
            anchors.left: art.right
            anchors.leftMargin: 12
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            StyledText {
                width: parent.width
                text: root.player?.trackTitle || "Unknown Track"
                elide: Text.ElideRight
                font.pixelSize: 13
                font.bold: true
            }

            StyledText {
                width: parent.width
                text: root.player?.trackArtist || "Unknown Artist"
                elide: Text.ElideRight
                font.pixelSize: 11
                color: Theme.fgDim
            }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8

                IconButton {
                    icon: "󰒮"
                    enabled: root.player?.canGoPrevious ?? false
                    onClicked: root.player.previous()
                }

                IconButton {
                    icon: root.playing ? "󰏤" : "󰐊"
                    iconColor: Theme.onAccent
                    bgNormal: Theme.pink
                    onClicked: root.player.togglePlaying()
                }

                IconButton {
                    icon: "󰒭"
                    enabled: root.player?.canGoNext ?? false
                    onClicked: root.player.next()
                }
            }
        }
    }
}
