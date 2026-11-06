pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.UPower

Singleton {
    id: root

    readonly property UPowerDevice dev: UPower.displayDevice
    readonly property UPowerDevice battery: UPower.devices.values.find(d => d.isLaptopBattery) ?? null
    readonly property var sys: Helper.state.battery
    readonly property bool present: battery !== null && (dev?.ready ?? false)

    readonly property int percent: {
        const p = dev?.percentage ?? 0;
        return Math.round(p <= 1 ? p * 100 : p);
    }
    readonly property int upState: dev?.state ?? UPowerDeviceState.Unknown

    readonly property bool onAc: !UPower.onBattery || (sys?.onAc === true)

    readonly property int state: {
        if (onAc && upState === UPowerDeviceState.Discharging)
            return percent < (chargeLimit || 100) ? UPowerDeviceState.Charging : UPowerDeviceState.PendingCharge;
        return upState;
    }
    readonly property bool charging: state === UPowerDeviceState.Charging
    readonly property real watts: Math.abs(dev?.changeRate ?? 0)

    readonly property string stateText: ({
            [UPowerDeviceState.Charging]: "Charging",
            [UPowerDeviceState.Discharging]: "Discharging",
            [UPowerDeviceState.FullyCharged]: "Full",
            [UPowerDeviceState.PendingCharge]: "Plugged in, not charging",
            [UPowerDeviceState.PendingDischarge]: "Plugged in",
            [UPowerDeviceState.Empty]: "Empty"
        })[state] ?? "Unknown"

    readonly property string timeText: {
        const s = charging ? (dev?.timeToFull ?? 0) : (onAc ? 0 : (dev?.timeToEmpty ?? 0));
        if (s <= 0)
            return "";
        const h = Math.floor(s / 3600);
        const m = Math.round((s % 3600) / 60);
        return (h > 0 ? `${h} h ${m} min` : `${m} min`) + (charging ? " to full" : " left");
    }

    readonly property string icon: {
        if (charging)
            return "󰂄";
        if (onAc)
            return "󰚥";
        const icons = ["󰂎", "󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹"];
        return icons[Math.min(10, Math.floor(percent / 10))];
    }

    readonly property int chargeLimit: sys?.chargeLimit ?? 0
    readonly property int cycles: sys?.cycles ?? 0
    readonly property int health: {
        if (battery?.healthSupported)
            return Math.round(battery.healthPercentage);
        return sys?.health ?? 0;
    }

    readonly property list<int> warnAt: Config.battery.warnAt ?? []
    property int lastWarned: 101

    function checkLow(): void {
        if (!present || onAc) {
            lastWarned = 101;
            return;
        }

        const reached = warnAt.filter(t => percent <= t && t < lastWarned);
        if (reached.length === 0)
            return;
        const t = Math.min(...reached);
        lastWarned = t;
        const critical = t <= 10;
        const body = critical ? "Plug in the charger now" : (timeText || "Battery is getting low");
        Helper.notify({
            app: "Battery",
            urgency: critical ? "critical" : "normal",
            icon: critical ? "battery-caution" : "battery-low",
            summary: `Battery ${percent}%`,
            body
        });
    }

    onPercentChanged: checkLow()
    onOnAcChanged: checkLow()

    function refresh(): void {
        Helper.call("battery.refresh", {}, null);
    }

    readonly property var limitCommand: Config.battery.limitCommand ?? []
    readonly property var limits: Config.battery.limits ?? []
    readonly property bool canSetLimit: chargeLimit > 0 && limitCommand.length > 0 && limits.length > 1

    function cycleChargeLimit(): void {
        if (!canSetLimit)
            return;
        const i = limits.indexOf(chargeLimit);
        const next = limits[(i + 1) % limits.length];
        Helper.call("battery.setLimit", { value: next }, (ok, error) => {
            if (!ok)
                console.warn("[battery] setLimit failed:", error);
        });
    }
}
