import QtQuick
import qs.components
import qs.services

PopoutPage {
    id: root

    readonly property var request: NetworkService.secretRequests[0] ?? null
    readonly property int queued: Math.max(0, NetworkService.secretRequests.length - 1)

    property string shownId: ""
    property var shownFields: []
    property var values: ({})
    property bool submitting: false
    property bool reveal: false

    readonly property var kinds: ({
            wifi: { icon: "󰖩", title: "Wi-Fi password" },
            vpn: { icon: "󰖂", title: "VPN password" },
            wired: { icon: "󰈀", title: "Network password" },
            other: { icon: "󰌆", title: "Password required" }
        })
    readonly property var kind: kinds[request?.kind] ?? kinds.other
    readonly property bool complete: shownFields.length > 0 && shownFields.every(f => (values[f.key] ?? "").length > 0)

    implicitWidth: 380
    implicitHeight: content.implicitHeight + 32

    onRequestChanged: {
        if (!request || request.id === shownId)
            return;
        shownId = request.id;
        shownFields = request.fields;
        values = {};
        submitting = false;
        reveal = false;
        if (request.retry)
            shake.restart();
        Qt.callLater(focusField, 0);
    }

    onCurrentChanged: {
        if (current)
            Qt.callLater(focusField, 0);
        else if (request && !submitting)
            NetworkService.cancelSecrets(request.id);
    }

    function focusField(i: int): void {
        fieldRepeater.itemAt(i)?.input.forceActiveFocus();
    }

    function submit(): void {
        if (!request || submitting || !complete)
            return;
        submitting = true;
        NetworkService.answerSecrets(request.id, values);
        values = {};
    }

    function cancel(): void {
        if (!request || submitting)
            return;
        submitting = true;
        NetworkService.cancelSecrets(request.id);
    }

    component DrawerButton: StyledRect {
        id: button

        property string text: ""
        property bool primary: false
        property bool busy: false

        signal clicked

        implicitWidth: Math.max(label.implicitWidth + 32, 92)
        implicitHeight: 32
        radius: 9
        opacity: enabled ? 1 : 0.45
        color: primary ? Theme.accentFill : Theme.layer
        border.width: 1
        border.color: primary ? Theme.accentOutline : Theme.outline

        Behavior on opacity { Anim { duration: Theme.anim.fast } }

        StyledText {
            id: label
            anchors.centerIn: parent
            text: button.text.toUpperCase()
            font.pixelSize: 11
            font.bold: true
            font.letterSpacing: 0.6
            color: button.primary ? Theme.blue : Theme.fgDim

            SequentialAnimation on opacity {
                running: button.busy
                loops: Animation.Infinite
                alwaysRunToEnd: true
                Anim { to: 0.4; duration: Theme.anim.slow }
                Anim { to: 1; duration: Theme.anim.slow }
            }
        }

        StateLayer {
            tint: button.primary ? Theme.blue : Theme.purple
            disabled: !button.enabled || button.busy
            onClicked: button.clicked()
        }
    }

    Column {
        id: content

        x: 16
        y: 16
        width: parent.width - 32
        spacing: 14

        Item {
            width: parent.width
            height: 44

            StyledRect {
                id: tile

                width: 44
                height: 44
                radius: 12
                color: Theme.accentFill
                border.width: 1
                border.color: Theme.accentOutline

                StyledText {
                    anchors.centerIn: parent
                    text: root.kind.icon
                    font.pixelSize: 20
                    color: Theme.blue
                }

                StyledRect {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: -5
                    width: 20
                    height: 20
                    radius: 10
                    color: root.request?.retry ? Theme.pink : Theme.purple
                    border.width: 2
                    border.color: Theme.surface

                    StyledText {
                        anchors.centerIn: parent
                        text: root.request?.retry ? "󰀦" : "󰌾"
                        font.pixelSize: 10
                        color: Theme.surface
                    }
                }
            }

            Column {
                anchors.left: tile.right
                anchors.leftMargin: 14
                anchors.right: queuedChip.visible ? queuedChip.left : parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3

                StyledText {
                    width: parent.width
                    text: root.kind.title
                    elide: Text.ElideRight
                    font.pixelSize: 14
                    font.bold: true
                }

                StyledText {
                    width: parent.width
                    text: root.request?.name ?? ""
                    elide: Text.ElideRight
                    color: Theme.fgDim
                }
            }

            ChipButton {
                id: queuedChip
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                visible: root.queued > 0
                interactive: false
                text: `+${root.queued}`
            }
        }

        StyledRect {
            width: parent.width
            height: 30
            visible: root.request?.retry ?? false
            radius: 8
            color: Theme.alpha(Theme.pink, 0.12)
            border.width: 1
            border.color: Theme.alpha(Theme.pink, 0.35)

            StyledText {
                anchors.left: parent.left
                anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                text: "Wrong password — try again"
                font.pixelSize: 11
                font.bold: true
                color: Theme.pink
            }
        }

        StyledText {
            width: parent.width
            visible: text.length > 0
            text: root.request?.message ?? ""
            wrapMode: Text.Wrap
            color: Theme.fgDim
        }

        Column {
            id: fields

            width: parent.width
            spacing: 8
            transform: Translate { id: shakeOffset }

            SequentialAnimation {
                id: shake
                Anim { target: shakeOffset; property: "x"; to: -9; duration: 45 }
                Anim { target: shakeOffset; property: "x"; to: 8; duration: 70 }
                Anim { target: shakeOffset; property: "x"; to: -5; duration: 60 }
                Anim { target: shakeOffset; property: "x"; to: 3; duration: 50 }
                Anim { target: shakeOffset; property: "x"; to: 0; duration: 40 }
            }

            Repeater {
                id: fieldRepeater

                model: root.shownFields

                StyledRect {
                    id: field

                    required property var modelData
                    required property int index
                    readonly property alias input: input
                    readonly property bool focused: input.activeFocus

                    width: fields.width
                    height: 42
                    radius: 11
                    color: focused ? Theme.alpha(Theme.blue, 0.07) : Theme.layer
                    border.width: 1
                    border.color: root.request?.retry && input.length === 0 ? Theme.alpha(Theme.pink, 0.5)
                        : focused ? Theme.accentOutline : Theme.outline

                    StyledText {
                        id: glyph
                        anchors.left: parent.left
                        anchors.leftMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰌾"
                        font.pixelSize: 14
                        color: field.focused ? Theme.blue : Theme.fgDim
                    }

                    TextInput {
                        id: input

                        anchors.left: glyph.right
                        anchors.leftMargin: 12
                        anchors.right: eye.left
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        clip: true
                        enabled: !root.submitting
                        activeFocusOnTab: true
                        echoMode: root.reveal ? TextInput.Normal : TextInput.Password
                        passwordCharacter: "•"
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        font.letterSpacing: root.reveal ? 0 : 1.5
                        color: Theme.fg
                        selectionColor: Theme.accentFill
                        selectedTextColor: Theme.fg
                        inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase

                        cursorDelegate: Rectangle {
                            width: 2
                            radius: 1
                            color: Theme.blue
                            visible: input.activeFocus

                            SequentialAnimation on opacity {
                                running: input.activeFocus
                                loops: Animation.Infinite
                                PropertyAction { value: 1 }
                                PauseAnimation { duration: 530 }
                                PropertyAction { value: 0 }
                                PauseAnimation { duration: 530 }
                            }
                        }

                        onTextChanged: root.values = Object.assign({}, root.values, { [field.modelData.key]: text })

                        Keys.onReturnPressed: field.next()
                        Keys.onEnterPressed: field.next()
                        Keys.onEscapePressed: root.cancel()

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: input.length === 0
                            text: field.modelData.label
                            font.pixelSize: 13
                            color: Theme.fgDim
                        }
                    }

                    IconButton {
                        id: eye
                        anchors.right: parent.right
                        anchors.rightMargin: 7
                        anchors.verticalCenter: parent.verticalCenter
                        visible: field.index === 0
                        width: visible ? 28 : 0
                        icon: root.reveal ? "󰈉" : "󰈈"
                        iconColor: root.reveal ? Theme.blue : Theme.fgDim
                        bgNormal: "transparent"
                        onClicked: {
                            root.reveal = !root.reveal;
                            input.forceActiveFocus();
                        }
                    }

                    function next(): void {
                        if (root.complete || index === fieldRepeater.count - 1)
                            root.submit();
                        else
                            root.focusField(index + 1);
                    }
                }
            }
        }

        Item {
            width: parent.width
            height: 32

            StyledText {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: root.submitting ? "Checking…" : "⏎ connect  ·  esc cancel"
                font.pixelSize: 10
                font.letterSpacing: 0.4
                color: Theme.fgDim
            }

            Row {
                anchors.right: parent.right
                spacing: 8

                DrawerButton {
                    text: "Cancel"
                    enabled: !root.submitting
                    onClicked: root.cancel()
                }

                DrawerButton {
                    primary: true
                    text: root.submitting ? "Connecting" : "Connect"
                    busy: root.submitting
                    enabled: root.complete || root.submitting
                    onClicked: root.submit()
                }
            }
        }
    }
}
