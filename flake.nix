{
  description = "hypruiqt - Hyprland Qt Quickshell desktop shell";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-unstable";
    quickshell = {
      url = "github:PopovNx/quickshell/workspace-capture";
      flake = false;
    };
  };

  outputs =
    { self, nixpkgs, quickshell }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      mkFor =
        pkgs:
        let
          inherit (pkgs) lib;

          quickshellFork = pkgs.quickshell.overrideAttrs { src = quickshell; };

          helper = pkgs.rustPlatform.buildRustPackage {
            pname = "hypruiqt-helper";
            version = "0.1.0";
            src = ./helper;
            cargoLock.lockFile = ./helper/Cargo.lock;
            nativeBuildInputs = [ pkgs.pkg-config ];
            buildInputs = [ pkgs.libvirt ];
            meta.mainProgram = "hypruiqt-helper";
          };

          shellSrc = lib.cleanSourceWith {
            src = ./.;
            filter = path: _type: !(builtins.elem path [ (toString ./helper) (toString ./assets) ]);
          };

          runtimeDeps = with pkgs; [
            quickshellFork
            helper
            cava
            coreutils
            bluez
            wireplumber
          ];

          launcherScript = ''
            export PATH="${pkgs.lib.makeBinPath runtimeDeps}:/run/current-system/sw/bin:/etc/profiles/per-user/$USER/bin:$PATH"
            export XDG_DATA_DIRS="$HOME/.nix-profile/share:/etc/profiles/per-user/$USER/share:/run/current-system/sw/share:/usr/share''${XDG_DATA_DIRS:+:$XDG_DATA_DIRS}"
            export QT_PLUGIN_PATH="${pkgs.qt6.qtdeclarative}/lib/qt-6/plugins:${pkgs.qt6.qtsvg}/lib/qt-6/plugins:${pkgs.qt6Packages.qt6ct}/lib/qt-6/plugins''${QT_PLUGIN_PATH:+:$QT_PLUGIN_PATH}"
            export QML2_IMPORT_PATH="${pkgs.qt6.qtdeclarative}/lib/qt-6/qml:${quickshellFork}/lib/qt-6/qml''${QML2_IMPORT_PATH:+:$QML2_IMPORT_PATH}"
            export QS_ICON_THEME="''${QS_ICON_THEME:-Papirus-Dark}"
            export QT_QPA_PLATFORMTHEME="''${QT_QPA_PLATFORMTHEME:-qt6ct}"
            exec ${quickshellFork}/bin/quickshell -p ${shellSrc} "$@"
          '';
        in
        {
          packages = {
            inherit helper;
            quickshell = quickshellFork;
            default = pkgs.writeShellScriptBin "hypruiqt" launcherScript;
          };

          checks = {
            inherit helper;
            helper-clippy = helper.overrideAttrs (old: {
              pname = "hypruiqt-helper-clippy";
              nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ pkgs.clippy ];
              buildPhase = ''
                runHook preBuild
                cargo clippy --offline --all-targets -- -D warnings
                runHook postBuild
              '';
              doCheck = false;
              installPhase = "touch $out";
            });
            qmllint = pkgs.runCommand "hypruiqt-qmllint" {
              nativeBuildInputs = [ pkgs.qt6.qtdeclarative ];
            } ''
              cd ${shellSrc}
              qmllint $(find . -name '*.qml' | sort)
              touch $out
            '';
          };

          devShell = pkgs.mkShell {
            packages = runtimeDeps ++ (with pkgs.qt6; [
              qtdeclarative
              qtwayland
            ]) ++ (with pkgs; [
              cargo
              rustc
              clippy
              rustfmt
              rust-analyzer
              pkg-config
              libvirt
            ]);

            shellHook = ''
              export QML_IMPORT_PATH="${pkgs.qt6.qtdeclarative}/lib/qt-6/qml:${quickshellFork}/lib/qt-6/qml:$PWD"
              export QML2_IMPORT_PATH="$QML_IMPORT_PATH"
            '';
          };
        };
    in
    {

      homeManagerModules.default =
        {
          config,
          lib,
          pkgs,
          ...
        }:
        let
          cfg = config.programs.hypruiqt;
          json = pkgs.formats.json { };
          configFile = json.generate "hypruiqt-config.json" cfg.settings;
        in
        {
          options.programs.hypruiqt = {
            enable = lib.mkEnableOption "the hypruiqt desktop shell";
            package = lib.mkOption {
              type = lib.types.package;
              default = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
              description = "The shell (launcher, helper and runtime dependencies).";
            };
            iconTheme = lib.mkOption {
              type = lib.types.str;
              default = "Papirus-Dark";
              description = "Icon theme passed via QS_ICON_THEME to the systemd service.";
            };

            settings = lib.mkOption {
              default = { };
              description = "Per-machine shell settings (config.json).";
              type = lib.types.submodule {
                freeformType = json.type;
                options =
                  let
                    inherit (lib) mkOption types;
                    autoOrBool =
                      default: description:
                      mkOption {
                        type = types.either (types.enum [ "auto" ]) types.bool;
                        inherit default description;
                      };
                  in
                  {
                    monitor = mkOption {
                      type = types.str;
                      default = "";
                      example = "eDP-1";
                      description = "Output for the bar, popups and desktop widgets (`hyprctl monitors`); \"\" or unplugged = the first one.";
                    };
                    bar =
                      {
                        monitors = mkOption {
                          type = types.either types.str (types.listOf types.str);
                          default = "primary";
                          example = "all";
                          description = "Monitors for the top bar: \"primary\" (Config.monitor), \"all\" (every connected output), an output name, or a list of output names.";
                        };
                      }
                      // lib.genAttrs [ "battery" "vm" "docker" "gpu" "claude" ] (
                        name: autoOrBool "auto" "Show the ${name} bar module: \"auto\" when this machine has it, or always / never."
                      )
                      // lib.genAttrs [ "cpu" "ram" "volume" "tray" "clock" "workspaces" "activeWindow" ] (
                        name: autoOrBool true "Show the ${name} bar module."
                      );
                    desktop = {
                      enabled = mkOption {
                        type = types.bool;
                        default = true;
                        description = "Enable the bottom desktop layer (left cards + right tiles).";
                      };
                      monitor = mkOption {
                        type = types.str;
                        default = "";
                        example = "eDP-1";
                        description = "Output for the desktop widgets (Health, NetUsage, Player, Mixer, Tiles); \"\" falls back to `monitor`.";
                      };
                      notifications = mkOption {
                        type = types.bool;
                        default = true;
                        description = "Run the built-in org.freedesktop.Notifications daemon and popup stack.";
                      };
                      notificationMonitor = mkOption {
                        type = types.str;
                        default = "";
                        example = "focused";
                        description = "Output for notification popups: \"\" (primary `monitor`), \"focused\" (follows active Hyprland monitor), or an output name.";
                      };
                      health = mkOption { type = types.bool; default = true; description = "Show the Health card."; };
                      netUsage = mkOption { type = types.bool; default = true; description = "Show the NetUsage card."; };
                      player = mkOption { type = types.bool; default = true; description = "Show the MPRIS player card."; };
                      mixer = mkOption { type = types.bool; default = true; description = "Show the audio Mixer card."; };
                      tiles = mkOption { type = types.bool; default = true; description = "Show the Eth/Wi-Fi/BT/VPN card."; };
                      overview = {
                        enabled = mkOption { type = types.bool; default = true; description = "Show live workspace previews on the desktop."; };
                        rows = mkOption {
                          type = types.listOf (types.listOf types.str);
                          default = [ [ "1" "2" "3" "4" ] ];
                          description = "Workspace names shown in the overview, row by row.";
                        };
                      };
                      tabs = {
                        eth = autoOrBool true "Show the Ethernet tab.";
                        wifi = autoOrBool "auto" "Show the Wi-Fi tab (\"auto\" when a Wi-Fi device is present).";
                        bt = autoOrBool "auto" "Show the Bluetooth tab (\"auto\" when a Bluetooth adapter is present).";
                        vpn = autoOrBool "auto" "Show the VPN tab (\"auto\" when at least one VPN provider is available).";
                      };
                    };
                    health = {
                      diskWarnPct = mkOption { type = types.ints.u8; default = 90; description = "Disk usage warning threshold, %."; };
                      diskErrorPct = mkOption { type = types.ints.u8; default = 97; description = "Disk usage error threshold, %."; };
                      tempWarnC = mkOption { type = types.ints.u8; default = 90; description = "CPU/GPU temperature warning threshold, °C."; };
                      ramWarnPct = mkOption { type = types.ints.u8; default = 95; description = "RAM usage warning threshold, %."; };
                    };
                    theme = {
                      fontFamily = mkOption { type = types.str; default = "JetBrains Mono"; description = "Primary UI font family."; };
                      fontSizeSmall = mkOption { type = types.ints.positive; default = 12; description = "Default small text pixel size."; };
                      barHeight = mkOption { type = types.ints.positive; default = 36; description = "Top bar height in pixels."; };
                      radius = mkOption { type = types.ints.unsigned; default = 12; description = "Card and drawer corner radius."; };
                      pillRadius = mkOption { type = types.ints.unsigned; default = 7; description = "Bar pill corner radius."; };
                      buttonRadius = mkOption { type = types.ints.unsigned; default = 6; description = "Button and workspace chip corner radius."; };
                      pink = mkOption { type = types.str; default = "#ffa2b9"; description = "Alert / pink accent color."; };
                      blue = mkOption { type = types.str; default = "#0080ff"; description = "Primary blue accent color."; };
                      purple = mkOption { type = types.str; default = "#e887ff"; description = "Secondary purple accent color."; };
                      fg = mkOption { type = types.str; default = "#f2f0ebf8"; description = "Primary foreground text color (AARRGGBB or RRGGBB)."; };
                      fgDim = mkOption { type = types.str; default = "#99b4a5c8"; description = "Secondary / dim foreground color."; };
                      onAccent = mkOption { type = types.str; default = "#0a0812"; description = "Text/icon color drawn on bright accent fills."; };
                      surface = mkOption { type = types.str; default = "#cc0a0812"; description = "Bar, drawer and desktop card background color."; };
                      layer = mkOption { type = types.str; default = "#0dffffff"; description = "Inner pill / chip / card fill color."; };
                      outline = mkOption { type = types.str; default = ""; description = "Surface outline color (\"\" = purple at 24% alpha)."; };
                      divider = mkOption { type = types.str; default = ""; description = "Hairline divider color (\"\" = purple at 16% alpha)."; };
                      accentFill = mkOption { type = types.str; default = ""; description = "Selected/active fill color (\"\" = blue at 20% alpha)."; };
                      accentOutline = mkOption { type = types.str; default = ""; description = "Selected/active border color (\"\" = blue at 50% alpha)."; };
                    };
                    claude = {
                      accounts = mkOption {
                        type = types.listOf (types.submodule {
                          options = {
                            id = mkOption { type = types.str; };
                            name = mkOption { type = types.str; };
                            color = mkOption {
                              type = types.enum [ "purple" "blue" "pink" ];
                              default = "purple";
                            };
                            configDir = mkOption { type = types.str; };
                          };
                        });
                        default = [ ];
                        description = "Claude Code accounts tracked via `hypruiqt-helper claude-hook <id>`.";
                      };
                      notifyOnReset = mkOption {
                        type = types.bool;
                        default = true;
                        description = "Notify once when a 5h window that reached resetArmAt resets.";
                      };
                      warnAt = mkOption {
                        type = types.ints.u8;
                        default = 80;
                        description = "Highlight Claude usage in pink at or above this percentage.";
                      };
                      resetArmAt = mkOption {
                        type = types.ints.u8;
                        default = 95;
                        description = "Arm the 5h reset notification only if usage reached this percentage.";
                      };
                    };
                    battery = {
                      warnAt = mkOption {
                        type = types.listOf types.ints.u8;
                        default = [ 20 10 5 ];
                        description = "Low-battery notifications at these levels, %.";
                      };
                      limitCommand = mkOption {
                        type = types.listOf types.str;
                        default = [ ];
                        example = [ "asusctl" "battery" "limit" ];
                        description = "Sets the charge limit, given the value as its last argument; [] shows the limit read-only.";
                      };
                      limits = mkOption {
                        type = types.listOf types.ints.u8;
                        default = [ 80 100 ];
                        description = "Values the charge-limit chip cycles through.";
                      };
                    };
                    hyprland = {
                      workspaceDispatch = mkOption {
                        type = types.enum [ "lua" "standard" ];
                        default = "lua";
                        description = "How workspace clicks dispatch: \"lua\" (`hyprctl repl`) or \"standard\" (`Hyprland.dispatch`).";
                      };
                    };
                    terminal = mkOption {
                      type = types.listOf types.str;
                      default = [ "alacritty" "--title" "{title}" "-e" ];
                      example = [ "kitty" "--title" "{title}" ];
                      description = "Opens logs (Docker, failed units): this command, `{title}` replaced, then the program.";
                    };
                    systemMonitor = mkOption {
                      type = types.listOf types.str;
                      default = [ "missioncenter" ];
                      description = "Started by the System drawer's button.";
                    };
                    vmConsole = mkOption {
                      type = types.listOf types.str;
                      default = [ "virt-viewer" "-c" "qemu:///system" "--wait" "{name}" ];
                      description = "Opens a VM console (`{name}` replaced by domain name).";
                    };
                    dockerLogs = mkOption {
                      type = types.listOf types.str;
                      default = [ "docker" "logs" "-f" "--tail" "300" "{name}" ];
                      description = "Command run inside `terminal` for Docker container logs (`{name}` replaced).";
                    };
                    journalLogs = mkOption {
                      type = types.listOf types.str;
                      default = [ "journalctl" "-b" "-n" "300" "-f" ];
                      description = "Base command run inside `terminal` for failed systemd unit logs.";
                    };
                  };
              };
            };
          };

          config = lib.mkIf cfg.enable {
            home.packages = [
              cfg.package
              self.packages.${pkgs.stdenv.hostPlatform.system}.helper
            ];
            xdg.configFile."hypruiqt/config.json".source = configFile;

            systemd.user.services.hyprui = {
              Unit = {
                Description = "hypruiqt desktop shell";
                After = [ "graphical-session.target" ];
                PartOf = [ "graphical-session.target" ];

                X-Restart-Triggers = [ "${configFile}" ];
              };
              Service = {
                ExecStart = lib.getExe cfg.package;
                Environment = [ "QS_ICON_THEME=${cfg.iconTheme}" ];
                Restart = "always";
                RestartSec = 2;
              };
              Install.WantedBy = [ "graphical-session.target" ];
            };
          };
        };

      packages = forAllSystems (pkgs: (mkFor pkgs).packages);
      checks = forAllSystems (pkgs: (mkFor pkgs).checks);
      devShells = forAllSystems (pkgs: { default = (mkFor pkgs).devShell; });
    };
}
