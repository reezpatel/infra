{
  # Run with: nix build -f nix/tests/divergent-desktop.nix
  # The VM uses the real divergent configuration, not a simplified replica.
  flake ? builtins.getFlake (toString ../.),
}:
let
  inherit (flake.inputs.nixpkgs) lib;
  pkgs = flake.inputs.nixpkgs.legacyPackages.x86_64-linux;
  dummySecret = pkgs.writeText "dummy-secret" "not-a-secret";
  host = flake.nixosConfigurations.divergent;
  test = pkgs.testers.runNixOSTest {
    name = "divergent-desktop";
    node.specialArgs = host._module.specialArgs // {
      inherit (flake) inputs;
      self = flake;
    };
    node.pkgsReadOnly = false;

    nodes.machine =
      { config, ... }:
      {
        imports = host._module.args.modules;

        # These services exercise unrelated host hardware, network credentials
        # and storage. Keep the desktop and two-runner-2 units as configured.
        services.netbird.enable = lib.mkForce false;
        services.prometheus.exporters.node.enable = lib.mkForce false;
        services.alloy.enable = lib.mkForce false;
        services.two-runner.primary.enable = lib.mkForce false;
        netboot-server.enable = lib.mkForce false;
        virtualisation.podman.enable = lib.mkForce false;
        services.target.enable = lib.mkForce false;
        age.secrets = lib.mkForce (
          lib.mapAttrs (_: _: {
            file = dummySecret;
            owner = lib.mkForce "root";
            group = lib.mkForce "root";
          }) host.config.age.secrets
        );
        systemd.services.two-runner-2.serviceConfig.LoadCredential = lib.mkForce [ ];
        systemd.services.two-runner-2.preStart = lib.mkForce ''
          mkdir -p /run/credentials/two-runner-2.service
          printf test-enrollment-token > /run/credentials/two-runner-2.service/enroll
        '';
        systemd.tmpfiles.rules = lib.mkAfter [ "d /workspace 0755 ${config.username} users -" ];

        # A VM does not have the server's root/boot/iSCSI devices.
        fileSystems = lib.mkForce {
          "/" = {
            device = "none";
            fsType = "tmpfs";
          };
        };
        boot.loader.grub.enable = lib.mkForce false;
        environment.systemPackages = with pkgs; [
          curl
          xauth
          xhost
          xdpyinfo
        ];
        swapDevices = lib.mkForce [ ];
        virtualisation = {
          memorySize = 4096;
          diskSize = 16384;
          cores = 4;
        };
      };

    testScript =
      { nodes, ... }:
      let
        config = nodes.machine;
        user = config.users.users.${config.username};
        uid = toString (if user.uid != null then user.uid else 1000);
        auth = "/var/lib/divergent-desktop/xauthority";
        display = "DISPLAY=:99 XAUTHORITY=${auth}";
        bus = "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/${uid}/bus";
      in
      ''
        machine.wait_for_unit("divergent-desktop.service")
        machine.wait_for_unit("divergent-desktop-web.service")
        machine.wait_until_succeeds("pgrep -xf xfce4-session", timeout=60)
        machine.wait_until_succeeds("pgrep -xf xfwm4", timeout=60)
        machine.wait_until_succeeds("pgrep -f xfce4-panel", timeout=60)
        machine.wait_until_succeeds("pgrep -f xfdesktop", timeout=60)
        machine.succeed("${display} xdpyinfo >/dev/null")
        machine.succeed("${display} xhost | grep -q 'access control enabled'")

        with subtest("Xfce has a desktop D-Bus session"):
            machine.succeed("su - ${user.name} -c '${bus} busctl --user --no-pager list' | grep -q xfconfd")

        with subtest("The desktop and VNC listeners stay on loopback"):
            machine.succeed("ss -lnt | grep '127.0.0.1:5999'")
            machine.succeed("ss -lnt | grep '127.0.0.1:6080'")
            machine.fail("ss -lnt | grep -E '(0[.]0[.]0[.]0|[*]):(5999|6080)'")
            machine.succeed("curl --fail --silent --show-error http://127.0.0.1:6080/vnc.html | grep -q noVNC")
            machine.succeed("test ! -e /etc/systemd/system/display-manager.service")

        with subtest("The browser runner inherits configured XDG resources"):
            env = machine.succeed("systemctl show two-runner-2 --property=Environment --value")
            data_dirs = "${config.systemd.services.two-runner-2.environment.XDG_DATA_DIRS}"
            config_dirs = "${config.systemd.services.two-runner-2.environment.XDG_CONFIG_DIRS}"
            assert data_dirs in env
            assert config_dirs in env
            assert "$HOME" not in data_dirs
            assert "$HOME" not in config_dirs
            assert "$USER" not in data_dirs
            assert "$USER" not in config_dirs
            assert "${config.services.displayManager.sessionData.desktops}/share" in data_dirs
      '';
  };
in
test
