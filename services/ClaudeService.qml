pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root

    readonly property int fiveHourSecs: 5 * 3600
    readonly property int sevenDaySecs: 7 * 86400
    readonly property real warnThreshold: Config.settings.claude?.warnAt ?? 80
    readonly property real _resetArmThreshold: Config.settings.claude?.resetArmAt ?? 95

    readonly property var data: Helper.state.claude
    readonly property bool available: data?.available ?? false
    readonly property var accounts: data?.accounts ?? []
    readonly property var visibleAccounts: accounts.filter(a => a.exists)

    property real now: Date.now() / 1000

    property var _armedReset: ({})

    onDataChanged: {
        now = Date.now() / 1000;
        _updateArmed();
        _checkResets();
    }

    Timer {
        interval: 30000
        running: root.available
        repeat: true
        onTriggered: {
            root.now = Date.now() / 1000;
            root._checkResets();
        }
    }

    function _updateArmed(): void {
        const next = Object.assign({}, _armedReset);
        for (const acc of accounts) {
            const w = acc.fiveHour;
            if (!w || !w.resetsAt)
                continue;
            if (w.resetsAt > now) {
                if (w.used >= _resetArmThreshold) {
                    next[acc.id] = { resetsAt: w.resetsAt, name: acc.name };
                } else if (next[acc.id] && next[acc.id].resetsAt !== w.resetsAt) {

                    delete next[acc.id];
                }
            }
        }
        _armedReset = next;
    }

    function _checkResets(): void {
        const notify = Config.settings.claude?.notifyOnReset ?? true;
        let changed = false;
        const next = Object.assign({}, _armedReset);
        for (const id in next) {
            const entry = next[id];
            if (now >= entry.resetsAt) {
                delete next[id];
                changed = true;
                if (notify) {
                    Helper.notify({
                        app: "Claude",
                        icon: "dialog-information",
                        summary: `Claude (${entry.name})`,
                        body: "5h rate limit has reset"
                    });
                }
            }
        }
        if (changed)
            _armedReset = next;
    }

    function colorFor(name: string): color {
        switch (name) {
        case "blue":
            return Theme.blue;
        case "pink":
            return Theme.pink;
        default:
            return Theme.purple;
        }
    }

    function windowState(win: var, durationSecs: int, nowSec: real): var {
        if (!win || !win.resetsAt)
            return { hasData: false, used: 0, remaining: 0, timeProgress: -1, reset: false };
        if (nowSec >= win.resetsAt)
            return { hasData: true, used: 0, remaining: 0, timeProgress: -1, reset: true };
        const remaining = Math.max(0, win.resetsAt - nowSec);
        const elapsed = Math.max(0, durationSecs - remaining);
        const timeProgress = Math.max(0, Math.min(1, elapsed / durationSecs));
        return { hasData: true, used: win.used, remaining, timeProgress, reset: false };
    }

    function barPercent(acc: var, nowSec: real): int {
        const w5 = windowState(acc.fiveHour, fiveHourSecs, nowSec);
        const w7 = windowState(acc.sevenDay, sevenDaySecs, nowSec);
        if (!w5.hasData && !w7.hasData)
            return -1;
        const u5 = w5.hasData ? w5.used : 0;
        const u7 = w7.hasData ? w7.used : 0;
        if (w7.hasData && u7 > u5 && u7 >= 70)
            return Math.round(u7);
        return Math.round(w5.hasData ? u5 : u7);
    }

    readonly property bool anyHigh: visibleAccounts.some(a => barPercent(a, now) >= warnThreshold)

    function shortModel(model: string): string {
        if (!model)
            return "";
        return model.replace(/^Claude\s+/i, "").replace(/\s*\([^)]*context[^)]*\)\s*$/i, "").trim();
    }

    function formatCountdown(secs: real): string {
        if (secs <= 0)
            return "reset";
        const mins = Math.ceil(secs / 60);
        if (mins < 60)
            return `${mins}m`;
        const hours = Math.floor(mins / 60);
        const remMins = mins % 60;
        if (hours < 24)
            return remMins > 0 ? `${hours}h ${remMins}m` : `${hours}h`;
        const days = Math.floor(hours / 24);
        const remHours = hours % 24;
        return remHours > 0 ? `${days}d ${remHours}h` : `${days}d`;
    }

    function formatAge(epoch: real, nowSec: real): string {
        if (!epoch || epoch <= 0)
            return "waiting for session";
        const diff = Math.max(0, Math.floor(nowSec - epoch));
        if (diff < 60)
            return "just now";
        const mins = Math.floor(diff / 60);
        if (mins < 60)
            return `${mins}m ago`;
        const hours = Math.floor(mins / 60);
        if (hours < 24)
            return `${hours}h ago`;
        return `${Math.floor(hours / 24)}d ago`;
    }
}
