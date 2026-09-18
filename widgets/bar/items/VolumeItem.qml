import QtQuick
import qs.services
import qs.components

Pill {
    id: root

    visible: Config.shows("volume", true)
    icon: AudioService.muted ? "󰝟" : "󰕾"
    value: `${AudioService.volume}%`
    iconColor: Theme.pink
    clickable: true

    onClicked: AudioService.toggleMute()

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        property real acc: 0

        onWheel: event => {
            const delta = event.angleDelta.y !== 0 ? event.angleDelta.y : event.pixelDelta.y * 4;
            acc += delta;
            while (Math.abs(acc) >= 120) {
                AudioService.stepVolume(acc > 0);
                acc -= Math.sign(acc) * 120;
            }
        }
    }
}
