import QtQuick
import Quickshell
import qs.components
import qs.services

PopoutPage {
    id: root

    property int monthOffset: 0

    readonly property date today: clock.date
    readonly property date shown: new Date(today.getFullYear(), today.getMonth() + monthOffset, 1)
    readonly property int leadingDays: (shown.getDay() + 6) % 7
    readonly property int daysInMonth: new Date(shown.getFullYear(), shown.getMonth() + 1, 0).getDate()

    implicitWidth: 240
    implicitHeight: content.implicitHeight + 20

    onCurrentChanged: if (current) monthOffset = 0

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    Column {
        id: content
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8

        StyledText {
            text: Qt.locale("en_US").standaloneMonthName(root.shown.getMonth()) + " " + root.shown.getFullYear()
            font.pixelSize: 13
            font.bold: true
        }

        Grid {
            width: parent.width
            columns: 7
            rowSpacing: 4

            Repeater {
                model: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]

                StyledText {
                    required property string modelData
                    width: content.width / 7
                    horizontalAlignment: Text.AlignHCenter
                    text: modelData
                    font.pixelSize: 10
                    font.bold: true
                    color: Theme.pink
                }
            }

            Repeater {
                model: 6 * 7

                StyledRect {
                    required property int index
                    readonly property int day: index - root.leadingDays + 1

                    readonly property int shownDay: new Date(root.shown.getFullYear(), root.shown.getMonth(), day).getDate()
                    readonly property bool inMonth: day >= 1 && day <= root.daysInMonth
                    readonly property bool isToday: inMonth && root.monthOffset === 0 && day === root.today.getDate()

                    width: content.width / 7
                    height: 24
                    radius: 6
                    color: isToday ? Theme.accentFill : "transparent"
                    border.width: 1
                    border.color: isToday ? Theme.accentOutline : "transparent"

                    StyledText {
                        anchors.centerIn: parent
                        text: parent.shownDay
                        opacity: parent.inMonth ? 1 : 0.35
                        font.pixelSize: 11
                        font.bold: parent.isToday
                        color: parent.isToday ? Theme.fg : Theme.fgDim
                    }
                }
            }
        }

        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            property real acc: 0

            onWheel: event => {
                acc += event.angleDelta.y !== 0 ? event.angleDelta.y : event.pixelDelta.y * 4;
                while (Math.abs(acc) >= 120) {
                    root.monthOffset += acc > 0 ? -1 : 1;
                    acc -= Math.sign(acc) * 120;
                }
            }
        }
    }
}
