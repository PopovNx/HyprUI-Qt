pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root

    readonly property string fontFamily: Config.theme?.fontFamily || "JetBrains Mono"
    readonly property int fontSizeSmall: Config.theme?.fontSizeSmall ?? 12

    readonly property int barHeight: Config.theme?.barHeight ?? 36

    readonly property int radius: Config.theme?.radius ?? 12
    readonly property int pillRadius: Config.theme?.pillRadius ?? 7
    readonly property int buttonRadius: Config.theme?.buttonRadius ?? 6

    readonly property color pink: Config.theme?.pink || "#ffa2b9"
    readonly property color blue: Config.theme?.blue || "#0080ff"
    readonly property color purple: Config.theme?.purple || "#e887ff"

    readonly property color fg: Config.theme?.fg || "#f2f0ebf8"
    readonly property color fgDim: Config.theme?.fgDim || "#99b4a5c8"
    readonly property color onAccent: Config.theme?.onAccent || "#0a0812"

    readonly property color surface: Config.theme?.surface || "#cc0a0812"
    readonly property color outline: Config.theme?.outline || alpha(purple, 0.24)
    readonly property color divider: Config.theme?.divider || alpha(purple, 0.16)

    readonly property color layer: Config.theme?.layer || "#0dffffff"

    readonly property color accentFill: Config.theme?.accentFill || alpha(blue, 0.2)
    readonly property color accentOutline: Config.theme?.accentOutline || alpha(blue, 0.5)

    function alpha(c: color, a: real): color {
        return Qt.rgba(c.r, c.g, c.b, a);
    }

    readonly property QtObject panel: QtObject {
        readonly property int width: 372
        readonly property int padX: 16
        readonly property int padY: 14
        readonly property int spacing: 10
        readonly property int listHeight: 240
    }

    readonly property QtObject notification: QtObject {
        readonly property int width: 380
    }

    readonly property QtObject anim: QtObject {
        readonly property int fast: 130
        readonly property int normal: 260
        readonly property int slow: 420

        readonly property list<real> standard: [0.2, 0, 0, 1, 1, 1]
        readonly property list<real> emphasized: [0.05, 0, 2 / 15, 0.06, 1 / 6, 0.4, 5 / 24, 0.82, 0.25, 1, 1, 1]
        readonly property list<real> emphasizedDecel: [0.05, 0.7, 0.1, 1, 1, 1]
        readonly property list<real> emphasizedAccel: [0.3, 0, 0.8, 0.15, 1, 1]
    }
}
