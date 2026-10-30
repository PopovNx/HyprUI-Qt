import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services
import qs.components

PanelWindow {
    id: root

    property int activeTab: 1

    property bool invertSlide: true

    readonly property var tabs: [
        { key: "eth", icon: "󰈀", label: "Eth", panel: wired },
        { key: "wifi", icon: "󰖩", label: "Wi-Fi", panel: wifi },
        { key: "bt", icon: "󰂯", label: "BT", panel: bt },
        { key: "vpn", icon: "󰖂", label: "VPN", panel: vpn }
    ]
    readonly property list<int> counts: [NetworkService.wiredConnections.length, NetworkService.networks.length, BluetoothService.devices.length, VpnService.count]
    readonly property var tabVisible: [
        Config.showsTab("eth", true),
        Config.showsTab("wifi", NetworkService.wifiDevice !== null),
        Config.showsTab("bt", BluetoothService.adapter !== null),
        Config.showsTab("vpn", VpnService.count > 0)
    ]
    readonly property int visibleTabCount: tabVisible.filter(v => v).length
    readonly property Item activePanel: tabs[activeTab].panel

    function _ensureVisibleTab(): void {
        if (tabVisible[activeTab])
            return;
        const idx = tabVisible.findIndex(v => v);
        if (idx >= 0)
            activeTab = idx;
    }

    onTabVisibleChanged: _ensureVisibleTab()
    Component.onCompleted: _ensureVisibleTab()

    anchors {
        top: true
        bottom: true
        right: true
    }
    margins {
        top: Theme.barHeight + 16
        right: 28
        bottom: 28
    }

    implicitWidth: Theme.panel.width
    color: "transparent"
    mask: Region {
        item: card.visible ? card : null
        Region { item: mixer.visible ? mixer : null }
    }

    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "desktop"
    exclusionMode: ExclusionMode.Ignore

    onActiveTabChanged: NetworkService.setScanning(activeTab === 1 && tabVisible[1])

    Binding {
        target: VpnService
        property: "live"
        value: card.visible && root.activeTab === 3
    }

    MixerCard {
        id: mixer

        visible: Config.desktop.mixer
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: card.visible ? card.top : parent.bottom
        anchors.bottomMargin: card.visible ? 12 : 0
    }

    PanelCard {
        id: card

        visible: Config.desktop.tiles && root.visibleTabCount > 0
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        spacing: 12

        Item {
            id: stack

            width: parent.width
            height: root.activePanel.implicitHeight
            clip: true

            Behavior on height {
                Anim {
                    duration: Theme.anim.slow
                    easing.bezierCurve: Theme.anim.emphasized
                }
            }

            TabPage { index: 0; WiredPanel { id: wired; width: parent.width } }
            TabPage { index: 1; WifiPanel { id: wifi; width: parent.width } }
            TabPage { index: 2; BluetoothPanel { id: bt; width: parent.width } }
            TabPage { index: 3; VpnPanel { id: vpn; width: parent.width } }
        }

        Row {
            id: tabBar
            visible: root.visibleTabCount > 1
            width: parent.width
            spacing: 6

            Repeater {
                model: root.tabs

                TabButton {
                    required property var modelData
                    required property int index

                    visible: root.tabVisible[index]
                    width: root.visibleTabCount > 0
                        ? (tabBar.width - tabBar.spacing * (root.visibleTabCount - 1)) / root.visibleTabCount
                        : 0
                    icon: modelData.icon
                    text: `${modelData.label} (${root.counts[index]})`
                    selected: root.activeTab === index
                    onClicked: root.activeTab = index
                }
            }
        }
    }

    component TabPage: Item {
        id: page

        required property int index
        readonly property bool current: root.activeTab === index
        readonly property int side: Math.sign(index - root.activeTab) * (root.invertSlide ? -1 : 1)

        width: stack.width
        height: children.length > 0 ? children[0].implicitHeight : 0
        y: stack.height - height

        x: side * 40
        opacity: current ? 1 : 0
        visible: opacity > 0
        enabled: current

        Behavior on x {
            Anim {
                duration: Theme.anim.slow
                easing.bezierCurve: Theme.anim.emphasizedDecel
            }
        }
        Behavior on opacity {
            Anim {
                duration: page.current ? Theme.anim.normal : Theme.anim.fast
            }
        }
    }
}
