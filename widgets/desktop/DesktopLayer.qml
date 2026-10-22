import Quickshell
import qs.widgets.desktop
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
}
