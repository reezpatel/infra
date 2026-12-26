# divergent — home server + fleet netboot/iSCSI server.
{
  inputs,
  self,
  ...
}:
{
  flake.nixosConfigurations.divergent = inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";

    modules = with self.modules.nixos; [
      base
      netboot-server
      twodb-runner
      two-runner
      twodb-worker

      # Host-specific
      inputs.disko.nixosModules.disko
      ./_disko.nix
      ./_hardware-configuration.nix

      (
        {
          config,
          lib,
          pkgs,
          ...
        }:
        {
          hostname = "divergent";

          # Isolated Browser MCP browsers on the trinity-gateway runner.
          # Each Toolkit space keeps its private Xvfb/openbox desktop and
          # loopback-only noVNC viewer, separate from the desktop below.
          services.two-runner.browsers = {
            enable = true;
            browserPackage = inputs.helium.packages.${pkgs.stdenv.hostPlatform.system}.helium;
          };

          # A separate, full remote desktop for interactive use. Xfce provides
          # the session environment; Xvnc keeps it independent of the physical
          # console and of Toolkit browser displays. Nothing listens on the LAN:
          # reach noVNC through `ssh -L 6080:127.0.0.1:6080 -p 7272
          # reezpatel@192.168.2.7`, then open http://localhost:6080/vnc.html.
          # SSH protects the session, so VNC itself needs no shared password.
          services.xserver = {
            enable = true;
            autorun = false;
            displayManager.lightdm.enable = false;
            desktopManager.xfce.enable = true;
          };
          services.displayManager.enable = true;

          systemd.services.divergent-desktop =
            let
              xfceSession = lib.findFirst (
                package: lib.elem "xfce" package.providedSessions
              ) (throw "The Xfce session is not enabled") config.services.displayManager.sessionPackages;
              xfceExec = lib.removePrefix "Exec=" (
                lib.findFirst (line: lib.hasPrefix "Exec=" line) (throw "The Xfce session has no Exec command") (
                  lib.splitString "\n" (builtins.readFile "${xfceSession}/share/xsessions/xfce.desktop")
                )
              );
              session = pkgs.writeShellApplication {
                name = "divergent-desktop-session";
                runtimeInputs = with pkgs; [
                  dbus
                  procps
                  systemd
                  tigervnc
                  util-linux
                  xauth
                  xrdb
                  xset
                ];
                text = ''
                  export DISPLAY=:99
                  export XDG_SESSION_TYPE=x11
                  export XDG_CURRENT_DESKTOP=XFCE
                  export DESKTOP_SESSION=xfce
                  DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus"
                  export DBUS_SESSION_BUS_ADDRESS
                  export XAUTHORITY=/var/lib/divergent-desktop/xauthority

                  xauth -f "$XAUTHORITY" add :99 . "$(mcookie)"
                  rm -f /tmp/.X99-lock /tmp/.X11-unix/X99
                  Xvnc :99 \
                    -auth "$XAUTHORITY" \
                    -desktop divergent \
                    -geometry 1920x1080 \
                    -depth 24 \
                    -localhost \
                    -rfbport 5999 \
                    -SecurityTypes None \
                    -AlwaysShared \
                    -AcceptSetDesktopSize \
                    -pn &
                  xvnc_pid=$!
                  trap 'kill "$xvnc_pid" 2>/dev/null || true' EXIT

                  for _ in $(seq 1 100); do
                    [ -S /tmp/.X11-unix/X99 ] && break
                    kill -0 "$xvnc_pid"
                    sleep 0.1
                  done
                  [ -S /tmp/.X11-unix/X99 ]

                  # Use the same wrapper and generated Xfce session as a
                  # graphical login: full profile resources, D-Bus and
                  # systemd user-session integration are included.
                  exec ${config.services.displayManager.sessionData.wrapper} ${xfceExec}
                '';
              };
            in
            {
              description = "Divergent Xfce desktop (loopback VNC)";
              wantedBy = [ "multi-user.target" ];
              after = [ "systemd-user-sessions.service" ];
              path = with pkgs; [
                bashInteractive
                coreutils
                dbus
                procps
                xauth
                xorg-server
              ];
              serviceConfig = {
                User = config.username;
                Group = "users";
                PAMName = "login";
                WorkingDirectory = "/home/${config.username}";
                StateDirectory = "divergent-desktop";
                StateDirectoryMode = "0700";
                ExecStartPre = lib.escapeShellArgs [
                  "${pkgs.bashInteractive}/bin/bash"
                  "-c"
                  "${pkgs.xauth}/bin/xauth -f /var/lib/divergent-desktop/xauthority add :99 . $(/run/current-system/sw/bin/mcookie)"
                ];
                ExecStart = lib.getExe session;
                Restart = "always";
                RestartSec = "5s";
              };
            };

          systemd.services.divergent-desktop-web = {
            description = "noVNC for divergent-desktop (loopback only)";
            wantedBy = [ "multi-user.target" ];
            requires = [ "divergent-desktop.service" ];
            after = [ "divergent-desktop.service" ];
            serviceConfig = {
              User = config.username;
              Group = "users";
              ExecStart = lib.escapeShellArgs [
                "${pkgs.python3Packages.websockify}/bin/websockify"
                "--web"
                "${pkgs.novnc}/share/webapps/novnc"
                "127.0.0.1:6080"
                "127.0.0.1:5999"
              ];
              Restart = "always";
              RestartSec = "5s";
            };
          };

          # LIO target config (generated via targetcli, edit + saveconfig to extend)
          # All fileio backstores live under /workspace/iscsi — don't start the
          # target when the data disk isn't mounted (dead USB enclosure would
          # otherwise leave the target pointing at a root-fs path).
          services.target.enable = true;
          services.target.config = builtins.fromJSON (builtins.readFile ./_target-saveconfig.json);
          systemd.services.iscsi-target.unitConfig.RequiresMountsFor = [ "/workspace" ];

          # Fleet served over TFTP + PXE proxy DHCP. Pis netboot via
          # EEPROM (BOOT_ORDER network-first, TFTP_PREFIX=0 -> <serial>/ dirs).
          # Boot files are pushed by the nodes themselves (rpi-netboot
          # netboot-boot-push); this list only seeds per-node dirs/permissions.
          netboot-server = {
            enable = true;
            interface = "eno1";
            serverIp = "192.168.2.7";
            pushAuthorizedKeys = [
              "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFK+hX5DZUmb+lDgy9gpGNh1PpsqCWvfUc3IRz3mQu3u netboot-push@fleet"
            ];
            nodes = [
              {
                id = "rpi1";
                serial = "b4f64b8d";
                mac = "dc:a6:32:d8:81:bb";
                iqn = "iqn.2026-08.local.rpi-1:initiator";
              }
              {
                id = "rpi2";
                serial = "cf9a1868";
                mac = "88:a2:9e:22:2c:45";
                iqn = "iqn.2026-08.local.rpi-2:initiator";
              }
              {
                id = "rpi3";
                serial = "09068024";
                mac = "dc:a6:32:d8:9e:18";
                iqn = "iqn.2026-08.local.rpi-3:initiator";
              }
              {
                id = "rpi4";
                serial = "835480c9";
                mac = "e4:5f:01:ba:33:df";
                iqn = "iqn.2026-08.local.rpi-4:initiator";
              }
              {
                id = "rpi5";
                serial = "7ce2faed";
                mac = "e4:5f:01:82:ae:e4";
                iqn = "iqn.2026-08.local.rpi-5:initiator";
                # Bypass the failing U-Boot PXE handoff and boot directly
                # from rpi5's serial-prefixed TFTP directory.
                firmwareBoot = true;
              }
              {
                # flaky-u-boot board: firmware-direct boot from its serial dir
                id = "rpi6";
                serial = "3fbee5af";
                iqn = "iqn.2026-08.local.rpi-6:initiator";
                firmwareBoot = true;
              }
              {
                # second flaky-u-boot board (same 88:a2:9e batch): firmware-direct
                id = "rpi7";
                serial = "032354f6";
                mac = "88:a2:9e:22:2b:6d";
                iqn = "iqn.2026-08.local.rpi-7:initiator";
                firmwareBoot = true;
              }
            ];
          };

          # Builds aarch64 images for the rpis locally
          boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

          # For attaching fleet LUNs locally (installs, rescue, fsck).
          environment.systemPackages = [
            pkgs.openiscsi
            pkgs.gptfdisk
            pkgs.e2fsprogs
            pkgs.parted
          ];

          systemd.tmpfiles.rules = [
            "d /workspace 0755 ${config.username} users -"
          ];
        }
      )
    ];
  };
}
