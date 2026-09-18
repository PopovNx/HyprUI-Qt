import QtQuick
import Quickshell
import qs.components
import qs.services

PopoutPage {
    id: root

    implicitWidth: 230
    implicitHeight: Math.min(460, Math.max(32, list.implicitHeight + 16))

    function cleanText(raw: string): string {
        return (raw ?? "").replace(/[_&]([a-zA-Z0-9])/g, "$1").replace(/<[^>]*>/g, "");
    }

    QsMenuOpener {
        id: opener
        menu: root.current ? BarService.trayMenu : null
    }

    Flickable {
        anchors.fill: parent
        anchors.margins: 8
        contentHeight: list.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: list
            width: parent.width
            spacing: 2

            Repeater {
                model: opener.children

                Column {
                    id: entry

                    required property QsMenuEntry modelData
                    property bool expanded: false

                    width: list.width
                    spacing: 2

                    Rectangle {
                        visible: entry.modelData.isSeparator
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width - 12
                        height: 1
                        color: Theme.divider
                    }

                    MenuRow {
                        visible: !entry.modelData.isSeparator
                        entry: entry.modelData
                        trailing: entry.modelData.hasChildren ? (entry.expanded ? "▾" : "▸") : ""
                        onActivated: {
                            if (entry.modelData.hasChildren)
                                entry.expanded = !entry.expanded;
                            else
                                root.trigger(entry.modelData);
                        }
                    }

                    Loader {
                        active: entry.expanded && entry.modelData.hasChildren
                        visible: active
                        width: parent.width

                        sourceComponent: Column {
                            spacing: 2
                            leftPadding: 10

                            QsMenuOpener {
                                id: subOpener
                                menu: entry.modelData
                            }

                            Repeater {
                                model: subOpener.children

                                MenuRow {
                                    required property QsMenuEntry modelData
                                    width: list.width - 10
                                    height: 26
                                    entry: modelData
                                    onActivated: root.trigger(modelData)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    function trigger(entry: QsMenuEntry): void {
        entry.triggered();
        BarService.close();
    }

    component MenuRow: StyledRect {
        id: row

        required property QsMenuEntry entry
        property string trailing: ""
        signal activated

        readonly property bool checked: entry.buttonType !== QsMenuButtonType.None && entry.checkState === Qt.Checked

        width: list.width
        height: 28
        radius: 6

        StyledText {
            id: check
            anchors.left: parent.left
            anchors.leftMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            visible: row.checked
            text: "✓"
            font.pixelSize: 11
            font.bold: true
            color: Theme.blue
        }

        StyledText {
            anchors.left: row.checked ? check.right : parent.left
            anchors.leftMargin: row.checked ? 6 : 8
            anchors.right: arrow.left
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            text: root.cleanText(row.entry.text)
            elide: Text.ElideRight
            color: row.entry.enabled ? Theme.fg : Theme.fgDim
        }

        StyledText {
            id: arrow
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            text: row.trailing
            font.pixelSize: 11
            color: Theme.fgDim
        }

        StateLayer {
            disabled: !row.entry.enabled
            onClicked: row.activated()
        }
    }
}
