# hypruiqt

Hyprland desktop shell built with Qt 6 / Quickshell (QML) and a Rust helper daemon.

![desktop](assets/desktop.png)

## Features

- **Top bar**: active window, MRU workspace switcher, system tray, volume, battery, CPU/GPU/RAM telemetry, clock & calendar, recording indicators, Docker stacks, libvirt VMs, and notifications.
- **Desktop widgets**: network traffic graph, MPRIS media player with cava visualizer, PipeWire per-app audio mixer, system health card, live workspace previews, and network/Bluetooth/VPN panels.
- **Native helper (`hypruiqt-helper`)**: Rust daemon communicating over JSON Lines for NetworkManager (including SecretAgent password prompts), Docker, libvirt, V4L2 camera detection, systemd units, VPNs (Tailscale, WireGuard, ZeroTier, WARP), and hardware telemetry.
- **Per-machine config**: NixOS Home Manager module (`programs.hypruiqt`) with live-reloaded `~/.config/hypruiqt/config.json`.

## Installation (Nix Flakes)

Add the flake input and enable the Home Manager module:

```nix
{
  inputs.hypruiqt.url = "github:PopovNx/HyprUI-Qt";
}
```

```nix
{ inputs, ... }: {
  imports = [ inputs.hypruiqt.homeManagerModules.default ];

  programs.hypruiqt = {
    enable = true;
    settings = {
      monitor = "DP-1";
      bar = {
        monitors = "primary";
        battery = "auto";
        gpu = "auto";
        docker = "auto";
        vm = "auto";
      };
    };
  };
}
```

## Development

```bash
nix develop
quickshell -p .
```

Build and run checks:

```bash
nix build
nix flake check
```
