pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root

    readonly property var failedUnits: Helper.state.units?.failed ?? []

    property var pending: ({})
    property var errors: ({})

    readonly property var problems: {
        const list = [];
        const add = p => list.push(p);

        if (helperDown)
            add({ key: "helper", severity: "error", icon: "󰚌", title: "hypruiqt-helper is not running", detail: "Network, Docker, VMs, stats and units are frozen" });

        for (const u of failedUnits) {
            const key = `unit:${u.scope}:${u.name}`;
            add({
                key,
                kind: "unit",
                target: u,
                severity: "error",
                icon: "󰒏",
                title: u.name,
                detail: `${u.scope} unit failed` + (u.description && u.description !== u.name ? ` · ${u.description}` : "")
            });
        }

        for (const d of VmService.domains.filter(d => d.state === "crashed"))
            add({ key: `vm:${d.name}`, severity: "error", icon: "󰍹", title: `VM ${d.name} crashed`, detail: "libvirt reports the domain as crashed" });

        for (const c of DockerService.containers.filter(c => DockerService.isBroken(c)))
            add({
                key: `docker:${c.id}`,
                kind: "docker",
                target: c,
                severity: "warning",
                icon: "󰡨",
                title: c.name,
                detail: (c.running && c.health === "unhealthy") ? `unhealthy · ${c.status}` : c.status
            });

        const diskWarn = (Config.health?.diskWarnPct ?? 90) / 100;
        const diskErr = (Config.health?.diskErrorPct ?? 97) / 100;
        const tempWarn = Config.health?.tempWarnC ?? 90;
        const ramWarn = Config.health?.ramWarnPct ?? 95;

        for (const d of SystemStatsService.disks.filter(d => d.total > 0 && d.used / d.total >= diskWarn))
            add({
                key: `disk:${d.mount}`,
                severity: d.used / d.total >= diskErr ? "error" : "warning",
                icon: "󰋊",
                title: `${d.mount} is almost full`,
                detail: `${Math.round(100 * d.used / d.total)}% used · ${SystemStatsService.formatSize(d.total - d.used)} free`
            });

        if (SystemStatsService.cpuTemp >= tempWarn)
            add({ key: "temp:cpu", severity: "warning", icon: "󰔏", title: `CPU at ${Math.round(SystemStatsService.cpuTemp)}°`, detail: "Check cooling and what is running" });
        for (const g of SystemStatsService.gpus.filter(g => (g.temp ?? 0) >= tempWarn))
            add({ key: `temp:${g.name}`, severity: "warning", icon: "󰔏", title: `${g.name} at ${Math.round(g.temp)}°`, detail: "GPU is running hot" });

        if (SystemStatsService.ramUsage >= ramWarn)
            add({ key: "ram", severity: "warning", icon: "󰾆", title: `RAM ${SystemStatsService.ramUsage}% used`, detail: "Close something before the OOM killer does" });

        const nm = Helper.state.nm;
        if (nm && nm.available === false)
            add({ key: "nm", severity: "warning", icon: "󰛳", title: "NetworkManager unavailable", detail: nm.error ?? "" });

        return list.sort((a, b) => (a.severity === "error" ? 0 : 1) - (b.severity === "error" ? 0 : 1));
    }

    function actionsFor(kind: string): list<string> {
        return kind === "unit" ? ["Restart", "Reset", "Logs"] : kind === "docker" ? ["Restart", "Logs"] : [];
    }

    function run(problem: var, action: string): void {
        const t = problem.target;
        if (problem.kind === "unit")
            action === "Logs" ? unitLogs(t) : unitAction(t, action.toLowerCase());
        else if (problem.kind === "docker")
            action === "Logs" ? DockerService.openLogs(t) : DockerService.act(t, "restart");
    }

    readonly property int errorCount: problems.filter(p => p.severity === "error").length

    function unitAction(unit: var, verb: string): void {
        const key = `unit:${unit.scope}:${unit.name}`;
        _set("errors", key, "");
        _set("pending", key, verb);
        Helper.call(`units.${verb}`, { name: unit.name, scope: unit.scope }, (ok, error) => {
            _set("pending", key, "");
            if (!ok)
                _set("errors", key, error);
        });
    }

    function unitLogs(unit: var): void {
        Config.openUnitLogs(unit.name, unit.scope);
    }

    function _set(prop: string, key: string, value: var): void {
        const next = Object.assign({}, root[prop]);
        if (value)
            next[key] = value;
        else
            delete next[key];
        root[prop] = next;
    }

    property bool helperDown: false

    Timer {
        interval: 6000
        running: !Helper.ready
        onTriggered: root.helperDown = true
    }

    Connections {
        target: Helper
        function onReadyChanged() {
            if (Helper.ready)
                root.helperDown = false;
        }
    }
}
