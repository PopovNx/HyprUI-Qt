pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property int protocolVersion: 1
    readonly property string binary: Quickshell.env("HYPRUIQT_HELPER") || "hypruiqt-helper"

    readonly property QtObject state: QtObject {
        property var battery: null
        property var camera: null
        property var claude: null
        property var docker: null
        property var nm: null
        property var secrets: null
        property var vm: null
        property var sys: null
        property var net: null
        property var units: null
        property var vpn: null
        property var gfx: null
    }
    readonly property bool ready: _hello

    readonly property var _topics: ["battery", "camera", "claude", "docker", "nm", "secrets", "vm", "sys", "net", "units", "vpn", "gfx"]
    property bool _hello: false
    property int _nextId: 1
    property var _callbacks: ({})

    function call(cmd: string, args: var, callback: var): void {
        if (!_hello) {
            callback?.(false, "helper is not running", null);
            return;
        }
        const id = _nextId++;
        if (callback)
            _callbacks[id] = callback;
        proc.write(JSON.stringify({ id, cmd, args: args ?? {} }) + "\n");
    }

    function notify(params: var): void {
        call("notify.send", params, null);
    }

    function copy(text: string): void {
        if (text)
            call("clipboard.copy", { text }, null);
    }

    function _handle(line: string): void {
        let msg;
        try {
            msg = JSON.parse(line);
        } catch (e) {
            console.warn("[helper] bad line:", line);
            return;
        }
        switch (msg.t) {
        case "hello":
            if (msg.version !== protocolVersion) {
                console.warn(`[helper] protocol ${msg.version}, expected ${protocolVersion}`);
                proc.signal(15);
                return;
            }
            _hello = true;
            break;
        case "state":
            if (_topics.includes(msg.topic))
                state[msg.topic] = msg.data;
            else
                console.warn("[helper] unknown topic:", msg.topic);
            break;
        case "reply": {
            const cb = _callbacks[msg.id];
            delete _callbacks[msg.id];
            cb?.(msg.ok, msg.error ?? "", msg.data ?? null);
            break;
        }
        }
    }

    function _reset(): void {
        _hello = false;
        for (const t of _topics)
            state[t] = null;
        const pending = _callbacks;
        _callbacks = {};
        for (const id in pending)
            pending[id](false, "helper exited", null);
    }

    Process {
        id: proc
        running: true
        command: [root.binary]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => root._handle(line)
        }
        stderr: SplitParser {
            onRead: line => console.warn("[helper]", line)
        }
        onRunningChanged: if (!running) {
            root._reset();
            restart.start();
        }
    }

    Timer {
        id: restart
        interval: 2000
        onTriggered: proc.running = true
    }
}
