pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root

    readonly property bool available: Helper.state.vm?.available ?? false

    readonly property var domains: Helper.state.vm?.domains ?? []
    readonly property var running: domains.filter(d => d.running)

    property bool live: false
    onLiveChanged: Helper.call("vm.live", { on: live }, null)

    Connections {
        target: Helper
        function onReadyChanged() {
            if (Helper.ready && root.live)
                Helper.call("vm.live", { on: true }, null);
        }
    }

    property var pending: ({})

    property var errors: ({})

    function act(name: string, verb: string): void {
        _set("errors", name, "");
        _set("pending", name, verb);
        pendingTimeout.restart();
        Helper.call("vm.act", { name, verb }, (ok, error) => {
            if (!ok) {
                _set("errors", name, error);
                _set("pending", name, "");
            } else if (verb !== "shutdown") {

                _set("pending", name, "");
            }
        });
    }

    function openConsole(name: string): void {
        Config.openVmConsole(name);
    }

    function _set(prop: string, key: string, value: var): void {
        const next = Object.assign({}, root[prop]);
        if (value)
            next[key] = value;
        else
            delete next[key];
        root[prop] = next;
    }

    property var _lastStates: ({})
    onDomainsChanged: {
        const states = {};
        for (const d of domains) {
            states[d.name] = d.state;
            if (_lastStates[d.name] !== undefined && _lastStates[d.name] !== d.state)
                _set("pending", d.name, "");
        }
        _lastStates = states;
    }

    Timer {
        id: pendingTimeout
        interval: 90000
        onTriggered: root.pending = {}
    }
}
