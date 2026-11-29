import QtQuick
import qs.components
import qs.services

PopoutPage {
    id: root

    implicitWidth: 340
    implicitHeight: Math.min(620, content.implicitHeight + 20)

    onCurrentChanged: if (current) ClaudeService.now = Date.now() / 1000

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
                    text: "Claude"
                    font.pixelSize: 13
                    font.bold: true
                }

                StyledText {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: "tick = elapsed window"
                    font.pixelSize: 10
                    color: Theme.fgDim
                }
            }

            StyledText {
                visible: ClaudeService.visibleAccounts.length === 0
                text: "No Claude config directories found"
                color: Theme.fgDim
            }

            Repeater {
                model: ClaudeService.visibleAccounts

                StyledRect {
                    id: card

                    required property var modelData

                    readonly property color accent: ClaudeService.colorFor(modelData.color)
                    readonly property var w5: ClaudeService.windowState(modelData.fiveHour, ClaudeService.fiveHourSecs, ClaudeService.now)
                    readonly property var w7: ClaudeService.windowState(modelData.sevenDay, ClaudeService.sevenDaySecs, ClaudeService.now)
                    readonly property var session: modelData.session ?? null
                    readonly property int headline: ClaudeService.barPercent(modelData, ClaudeService.now)
                    readonly property bool high: headline >= ClaudeService.warnThreshold
                    readonly property bool empty: !w5.hasData && !w7.hasData && !session

                    width: content.width
                    height: inner.implicitHeight + 24
                    radius: 10
                    color: Theme.layer
                    border.width: 1
                    border.color: high ? Theme.alpha(Theme.pink, 0.35) : "transparent"

                    Column {
                        id: inner
                        x: 12
                        y: 12
                        width: parent.width - 24
                        spacing: 10

                        Item {
                            width: parent.width
                            height: 18

                            Rectangle {
                                id: dot
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                width: 8
                                height: 8
                                radius: 4
                                color: card.high ? Theme.pink : card.accent
                            }

                            StyledText {
                                anchors.left: dot.right
                                anchors.leftMargin: 8
                                anchors.right: age.left
                                anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                text: card.modelData.name
                                elide: Text.ElideRight
                                font.pixelSize: 12
                                font.bold: true
                            }

                            StyledText {
                                id: age
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                text: ClaudeService.formatAge(card.modelData.limitsUpdatedAt || card.modelData.updatedAt, ClaudeService.now)
                                font.pixelSize: 10
                                color: Theme.fgDim
                            }
                        }

                        Meter {
                            width: parent.width
                            label: "5H SESSION"
                            value: !card.w5.hasData ? "—"
                                : card.w5.reset ? "0% · reset"
                                : `${Math.round(card.w5.used)}% · ${ClaudeService.formatCountdown(card.w5.remaining)}`
                            fraction: card.w5.hasData ? card.w5.used / 100 : 0
                            marker: card.w5.timeProgress
                            accent: card.w5.used >= ClaudeService.warnThreshold ? Theme.pink : card.accent
                        }

                        Meter {
                            width: parent.width
                            label: "7D WEEKLY"
                            value: !card.w7.hasData ? "—"
                                : card.w7.reset ? "0% · reset"
                                : `${Math.round(card.w7.used)}% · ${ClaudeService.formatCountdown(card.w7.remaining)}`
                            fraction: card.w7.hasData ? card.w7.used / 100 : 0
                            marker: card.w7.timeProgress
                            accent: card.w7.used >= ClaudeService.warnThreshold ? Theme.pink : card.accent
                        }

                        Column {
                            visible: card.session !== null
                            width: parent.width
                            spacing: 6

                            Rectangle {
                                width: parent.width
                                height: 1
                                color: Theme.divider
                            }

                            Item {
                                width: parent.width
                                height: sessionLeft.implicitHeight

                                StyledText {
                                    id: sessionLeft
                                    anchors.left: parent.left
                                    anchors.right: sessionRight.left
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    elide: Text.ElideRight
                                    font.pixelSize: 11
                                    text: {
                                        if (!card.session)
                                            return "";
                                        const m = ClaudeService.shortModel(card.session.model);
                                        const p = card.session.project;
                                        return m && p ? `${m} · ${p}` : (m || p);
                                    }
                                    color: Theme.fg
                                }

                                StyledText {
                                    id: sessionRight
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    font.pixelSize: 10
                                    font.features: ({ "tnum": 1 })
                                    text: {
                                        if (!card.session)
                                            return "";
                                        const parts = [];
                                        if (card.session.contextPct !== undefined && card.session.contextPct !== null)
                                            parts.push(`ctx ${Math.round(card.session.contextPct)}%`);
                                        if (card.session.costUsd !== undefined && card.session.costUsd !== null && card.session.costUsd > 0)
                                            parts.push(`$${card.session.costUsd.toFixed(2)}`);
                                        return parts.join(" · ");
                                    }
                                    color: (card.session?.contextPct ?? 0) >= 80 ? Theme.pink : Theme.fgDim
                                }
                            }
                        }

                        StyledText {
                            visible: card.empty
                            width: parent.width
                            wrapMode: Text.Wrap
                            text: `statusLine: hypruiqt-helper claude-hook ${card.modelData.id}`
                            font.pixelSize: 10
                            color: Theme.fgDim
                        }
                    }
                }
            }
        }
    }
}
