pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root

    readonly property bool available: Helper.state.docker?.available ?? false

    readonly property var containers: Helper.state.docker?.containers ?? []
    readonly property int activeContainers: containers.filter(c => c.running).length

    readonly property var stacks: {
        const groups = {};
        for (const c of containers) {
            if (!groups[c.stack])
                groups[c.stack] = [];
            groups[c.stack].push(c);
        }
        return Object.keys(groups).sort((a, b) => (a === "") - (b === "") || a.localeCompare(b)).map(name => ({
            name,
            containers: groups[name].sort((a, b) => a.service.localeCompare(b.service)),
            running: groups[name].filter(c => c.running).length
        }));
    }

    property var pending: ({})
    property var errors: ({})

    function act(container: var, verb: string): void {
        const id = container.id;
        _set("errors", id, "");
        _set("pending", id, verb);
        Helper.call("docker.act", { id, verb }, (ok, error) => {
            _set("pending", id, "");
            if (!ok)
                _set("errors", id, error);
        });
    }

    function actStack(stack: var, verb: string): void {
        for (const c of stack.containers)
            if (verb !== "start" || !c.running)
                act(c, verb);
    }

    function openLogs(container: var): void {
        Config.openDockerLogs(container.name);
    }

    function isBroken(c: var): bool {
        const code = Number((c.status.match(/^Exited \((\d+)\)/) ?? [])[1] ?? 0);
        return (c.running && c.health === "unhealthy") || c.state === "dead" || c.state === "restarting" || code !== 0;
    }

    function _set(prop: string, key: string, value: var): void {
        const next = Object.assign({}, root[prop]);
        if (value)
            next[key] = value;
        else
            delete next[key];
        root[prop] = next;
    }

    function refresh(): void {
        Helper.call("docker.refresh", {}, null);
    }
}
