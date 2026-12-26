pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property var defaults: ({
            monitor: "",
            bar: {
                monitors: "primary",
                battery: "auto",
                vm: "auto",
                docker: "auto",
                gpu: "auto",
                claude: "auto",
                cpu: true,
                ram: true,
                volume: true,
                tray: true,
                clock: true,
                workspaces: true,
                activeWindow: true
            },
            desktop: {
                enabled: true,
                monitor: "",
                notifications: true,
                notificationMonitor: "",
                health: true,
                netUsage: true,
                player: true,
                mixer: true,
                tiles: true,
                overview: {
                    enabled: true,
                    rows: [["1", "2", "3", "4"]]
                },
                tabs: {
                    eth: true,
                    wifi: "auto",
                    bt: "auto",
                    vpn: "auto"
                }
            },
            health: {
                diskWarnPct: 90,
                diskErrorPct: 97,
                tempWarnC: 90,
                ramWarnPct: 95
            },
            theme: {
                fontFamily: "JetBrains Mono",
                fontSizeSmall: 12,
                barHeight: 36,
                radius: 12,
                pillRadius: 7,
                buttonRadius: 6,
                pink: "#ffa2b9",
                blue: "#0080ff",
                purple: "#e887ff",
                fg: "#f2f0ebf8",
                fgDim: "#99b4a5c8",
                onAccent: "#0a0812",
                surface: "#cc0a0812",
                layer: "#0dffffff",

                outline: "",
                divider: "",
                accentFill: "",
                accentOutline: ""
            },
            battery: { warnAt: [20, 10, 5], limitCommand: [], limits: [80, 100] },
            claude: {
                accounts: [],
                notifyOnReset: true,
                warnAt: 80,
                resetArmAt: 95
            },
            terminal: ["alacritty", "--title", "{title}", "-e"],
            systemMonitor: ["missioncenter"],
            vmConsole: ["virt-viewer", "-c", "qemu:///system", "--wait", "{name}"],
            dockerLogs: ["docker", "logs", "-f", "--tail", "300", "{name}"],
            journalLogs: ["journalctl", "-b", "-n", "300", "-f"]
        })

    readonly property string path: `${Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config"}/hypruiqt/config.json`

    readonly property var settings: _merge(defaults, _user)

    readonly property string monitor: settings.monitor ?? ""
    readonly property var battery: settings.battery
    readonly property var desktop: settings.desktop
    readonly property var health: settings.health
    readonly property var theme: settings.theme

    function _syncHelper(): void {
        if (!Helper.ready)
            return;
        Helper.call("config.apply", {
            battery: settings.battery,
            claude: settings.claude
        }, null);
    }

    onSettingsChanged: _syncHelper()
    Component.onCompleted: _syncHelper()

    Connections {
        target: Helper
        function onReadyChanged() {
            if (Helper.ready)
                root._syncHelper();
        }
    }

    function _fill(argv: var, key: string, value: string): var {
        return argv.map(a => a === key ? value : a);
    }

    function _openInTerminal(title: string, argv: var): void {
        Quickshell.execDetached([..._fill(settings.terminal, "{title}", title), ...argv]);
    }

    function openSystemMonitor(): void {
        Quickshell.execDetached(settings.systemMonitor);
    }

    function openVmConsole(name: string): void {
        Quickshell.execDetached(_fill(settings.vmConsole, "{name}", name));
    }

    function openDockerLogs(name: string): void {
        _openInTerminal(`docker logs: ${name}`, _fill(settings.dockerLogs, "{name}", name));
    }

    function openUnitLogs(name: string, scope: string): void {
        _openInTerminal(`journal: ${name}`, [...settings.journalLogs, scope === "user" ? "--user-unit" : "-u", name]);
    }

    function shows(module: string, available: bool): bool {
        const v = settings.bar?.[module] ?? "auto";
        return v === "auto" ? available : v === true;
    }

    function showsTab(tab: string, available: bool): bool {
        const v = settings.desktop?.tabs?.[tab] ?? "auto";
        return v === "auto" ? available : v === true;
    }

    readonly property var _user: {
        const text = file.text();
        if (!text.trim())
            return {};
        try {
            const parsed = JSON.parse(text);
            return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : {};
        } catch (e) {
            console.warn(`[config] ${root.path}: ${e}`);
            return {};
        }
    }

    function _merge(base: var, over: var): var {
        const out = Object.assign({}, base);
        for (const key in over) {
            const b = base?.[key], o = over[key];
            const isObj = v => v && typeof v === "object" && !Array.isArray(v);
            out[key] = isObj(b) && isObj(o) ? _merge(b, o) : o;
        }
        return out;
    }

    FileView {
        id: file
        path: root.path
        blockLoading: true
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
    }
}
