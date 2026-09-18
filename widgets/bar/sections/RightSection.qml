import QtQuick
import qs.components
import qs.services
import qs.widgets.bar.items

Row {
    id: root
    spacing: 6

    RecordingItem {}

    VmItem {
        id: vm
    }

    Separator {
        visible: vm.visible
    }

    ClaudeItem {
        id: claude
    }

    Separator {
        visible: claude.visible
    }

    DockerItem {
        id: docker
    }

    Separator {
        visible: docker.visible
    }

    SysTrayItem {
        id: tray
    }

    Separator {
        visible: tray.visible
    }

    CpuItem {
        id: cpu
    }

    GpuItem {
        id: gpu
    }

    RamItem {
        id: ram
    }

    VolumeItem {
        id: volume
    }

    BatteryItem {
        id: battery
    }

    Separator {
        visible: clock.visible && (cpu.visible || gpu.visible || ram.visible || volume.visible || battery.visible)
    }

    ClockItem {
        id: clock
    }
}
