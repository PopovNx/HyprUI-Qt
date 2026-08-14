import Quickshell
import Quickshell.Hyprland
import QtQuick
import qs.services
import qs.widgets.bar
import qs.widgets.desktop
import qs.widgets.notifications

ShellRoot {
    id: root

    function screenByName(name: string): ShellScreen {
        if (!name)
            return null;
        for (let i = 0; i < Quickshell.screens.length; i++) {
            if (Quickshell.screens[i].name === name)
                return Quickshell.screens[i];
        }
        return null;
    }

    readonly property ShellScreen primaryScreen: screenByName(Config.monitor) ?? (Quickshell.screens[0] || null)

    readonly property var barScreens: {
        const spec = Config.settings.bar?.monitors ?? "primary";
        if (spec === "all")
            return [...Quickshell.screens];
        if (!spec || spec === "primary")
            return primaryScreen ? [primaryScreen] : [];
        const wanted = Array.isArray(spec) ? spec : [spec];
        const matched = wanted.map(n => screenByName(n)).filter(s => s !== null);
        return matched.length > 0 ? matched : (primaryScreen ? [primaryScreen] : []);
    }

    readonly property ShellScreen desktopScreen: screenByName(Config.desktop?.monitor ?? "") ?? primaryScreen

    readonly property ShellScreen notificationScreen: {
        const spec = Config.desktop?.notificationMonitor ?? "";
        if (spec === "focused")
            return screenByName(Hyprland.focusedMonitor?.name ?? "") ?? primaryScreen;
        return screenByName(spec) ?? primaryScreen;
    }

    Binding {
        target: BarService
        property: "barScreenNames"
        value: root.barScreens.map(s => s.name)
    }

    Variants {
        model: root.barScreens
        BarWindow {
            required property ShellScreen modelData
            screen: modelData
        }
    }

    LazyLoader {
        active: Config.desktop.notifications && root.notificationScreen !== null
        NotificationPopups {
            screen: root.notificationScreen
        }
    }

    LazyLoader {
        active: Config.desktop.enabled && root.desktopScreen !== null
        DesktopLayer {
            screen: root.desktopScreen
        }
    }
}
