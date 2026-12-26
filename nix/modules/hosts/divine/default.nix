# divine — primary workstation: niri desktop, CUDA dev, GPU/Thunderbolt
# handover to a Windows VM, embedded/hardware tooling.
{
  inputs,
  self,
  ...
}:
{
  flake.nixosConfigurations.divine = inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";

    modules = with self.modules.nixos; [
      workstation
      samba
      android
      twodb-runner
      two-runner
      twodb-worker

      # Host-specific
      inputs.disko.nixosModules.disko
      ./_disko.nix
      ./_hardware-configuration.nix

      ./_storage.nix
      ./_desktop.nix
      ./_pkgs.nix
      (import ./_home.nix { inherit inputs self; })

      # Identity + feature configuration
      ({lib, ...}: {
        nixpkgs.overlays = [
          (_final: prev: {
            nrfutil = prev.nrfutil.override {
              versionCheckHook = prev.emptyDirectory;
            };
          })
        ];
        hostname = "divine";
        # Chrome-per-space for the Toolkit Chrome host connector (runs on two-runner-2).
        services.two-runner.browsers.enable = true;
        nvidiaGpu.enableCuda = true;
        # AI pipelines for Dispatch/Toolkit; gpu = true exposes the NVIDIA driver so whisper runs on CUDA.
        services.two-runner.pipelines = {
          enable = true;
          gpu = true;
          concurrency = 1;
        };
        # Vite dev-server defaults (5173 + --port increments) + a broad dev
        # range, opened on the LAN NICs only. Interface globs use IPTABLES
        # syntax — trailing '+' (enp+/wlp+), NOT '*' (which is matched
        # literally and never hits enp8s0/wlp9s0). NOT opened on the
        # wildcard/public interface, so dev servers stay reachable from the
        # Macs but not from beyond the LAN. NB: merges with _desktop.nix's
        # NFS ports on the default interface.
        networking.firewall.interfaces = {
          "enp+".allowedTCPPorts = [
            5173
            5174
            5175
            5176
            5177
          ]
          ++ lib.range 6100 6900;
          "wlp+".allowedTCPPorts = [
            5173
            5174
            5175
            5176
            5177
          ]
          ++ lib.range 6100 6900;
        };

        # GPU/display pinning for KWin lives in ./_desktop.nix.

        services.upower.enable = true;
        services.power-profiles-daemon.enable = true;
        services.hardware.bolt.enable = true;
        services.gvfs.enable = true;
        services.udisks2.enable = true;
        services.printing.enable = true;
        services.avahi = {
          enable = true;
          nssmdns4 = true;
          openFirewall = true;
        };
        hardware.bluetooth.enable = true;

        # Disable systemd-oomd to prevent aggressive process killing
        # (especially problematic without swap configured)
        systemd.oomd.enable = false;
      })
    ];
  };
}
