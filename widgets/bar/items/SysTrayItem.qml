import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.SystemTray
import qs.components
import qs.services

Row {
    id: root

    visible: Config.shows("tray", SystemTray.items.values.length > 0)
    spacing: 3
    anchors.verticalCenter: parent?.verticalCenter

    function resolveIcon(item: SystemTrayItem): string {
        const ic = item.icon ?? "";
        if (ic.startsWith("image://qspixmap/") || ic.startsWith("/") || ic.startsWith("file://"))
            return ic;

        const lookup = (...names) => {
            for (const n of names) {
                const p = n ? Quickshell.iconPath(n, true) : "";
                if (p)
                    return p;
            }
            return "";
        };

        if (ic.includes("?path=")) {
            const [base, dir] = ic.split("?path=");
            const file = base.slice(base.lastIndexOf("/") + 1);
            return lookup(file) || Qt.resolvedUrl(`${dir}/${file}`);
        }

        const name = ic.replace(/^image:\/\/icon\//, "");
        const appId = (item.id ?? "").replace(/^\./, "").replace(/-wrapped$/, "");
        return lookup(name)
            || (name.startsWith("state-") ? lookup(`Nextcloud_${name.slice(6)}`, "Nextcloud") : "")
            || (name.startsWith("battery") ? lookup("solaar", "battery") : "")
            || lookup(appId, appId.toLowerCase(), item.title, item.title?.toLowerCase())
            || (ic.startsWith("image://") ? ic : "");
    }

    Repeater {
        model: SystemTray.items

        StyledRect {
            id: tray

            required property SystemTrayItem modelData

            anchors.verticalCenter: parent.verticalCenter
            width: 22
            height: 22
            radius: Theme.pillRadius

            IconImage {
                id: icon
                anchors.centerIn: parent
                implicitSize: 16
                source: root.resolveIcon(tray.modelData)
                visible: source != "" && status === Image.Ready
            }

            StyledText {
                anchors.centerIn: parent
                visible: !icon.visible
                text: "󰍜"
                color: Theme.purple
            }

            StateLayer {
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: event => {
                    const item = tray.modelData;
                    const wantsMenu = event.button === Qt.RightButton || item.onlyMenu;
                    if (wantsMenu && item.hasMenu)
                        BarService.toggleTray(tray, item.menu);
                    else if (event.button === Qt.RightButton)
                        item.secondaryActivate();
                    else
                        item.activate();
                }
            }
        }
    }
}
