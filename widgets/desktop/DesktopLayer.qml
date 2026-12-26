import Quickshell
import qs.services
import qs.widgets.desktop
import qs.widgets.desktop.overview
import qs.widgets.desktop.tiles

Scope {
    id: root

    property ShellScreen screen: null

    DesktopLeft {
        screen: root.screen
    }

    DesktopTiles {
        screen: root.screen
    }

    LazyLoader {
        active: Config.desktop.overview.enabled

        WorkspaceOverview {
            screen: root.screen
        }
    }
}
