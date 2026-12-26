{ ... }:
let
  packages = pkgs: {
    worker = pkgs.callPackage ../../pkgs/twodb-worker.nix { };
    code-server = pkgs.callPackage ../../pkgs/code-server.nix { };
  };
in
{
  # twodb-worker — the program of Decode (TwoDB v4) on each machine: coding
  # agents, terminals, the editor (code-server), and jobs of Dispatch v4.
  # Runs ALONGSIDE two-runner, which serves the old Dispatch on trinity.
  #
  # It needs no secret. Sign each machine in ONCE, as the primary user:
  #   twodb-worker login app.twodb.io     (enter the code in the browser)
  # Its own key is then kept in the data folder and survives updates:
  #   NixOS  ~/.local/share/twodb-worker
  #   macOS  ~/Library/Application Support/twodb-worker (also used by Decode.app)
  #
  # The worker dials out to the hub for jobs. Apps on other machines connect
  # directly to :4821 on the NetBird address (TLS, a key for each app).
  flake.modules.nixos.twodb-worker =
    { config, pkgs, ... }:
    let
      home = "/home/${config.username}";
      p = packages pkgs;
    in
    {
      # For `twodb-worker login`, and so that the worker finds code-server.
      environment.systemPackages = [
        p.worker
        p.code-server
      ];

      networking.firewall.interfaces."nb-default".allowedTCPPorts = [ 4821 ];

      systemd.services.twodb-worker = {
        description = "TwoDB worker (Decode)";
        wantedBy = [ "multi-user.target" ];
        after = [
          "network-online.target"
          "netbird-default.service"
        ];
        wants = [ "network-online.target" ];
        environment = {
          HOME = home;
          USER = config.username;
          LOGNAME = config.username;
          SHELL = "/run/current-system/sw/bin/zsh";
          # What the user has in a terminal: git, node, claude, agy, ...
          PATH = pkgs.lib.mkForce (
            pkgs.lib.concatStringsSep ":" [
              "/run/wrappers/bin"
              "${home}/.local/bin"
              "${home}/.nix-profile/bin"
              "/etc/profiles/per-user/${config.username}/bin"
              "/run/current-system/sw/bin"
            ]
          );
        };
        serviceConfig = {
          ExecStart = "${p.worker}/bin/twodb-worker serve";
          User = config.username;
          Group = "users";
          WorkingDirectory = home;
          # Terminals and jobs (twodb-holder) go on when the worker is updated.
          KillMode = "process";
          Restart = "always";
          RestartSec = "5s";
        };
      };
    };

  flake.modules.darwin.twodb-worker =
    { config, pkgs, ... }:
    let
      p = packages pkgs;
    in
    {
      environment.systemPackages = [
        p.worker
        p.code-server
      ];

      # A user agent, not a daemon: only the login session can use the keychain
      # (same reasoning as two-runner). The login shell gives it the PATH of a
      # terminal. Decode.app sees that it runs and does not install its own.
      launchd.user.agents.twodb-worker.serviceConfig = {
        Label = "dev.twodb.worker";
        ProgramArguments = [
          "/bin/sh"
          "-c"
          "/bin/wait4path /nix/store && exec /bin/zsh -lc 'exec \"$0\" serve' ${p.worker}/bin/twodb-worker"
        ];
        RunAtLoad = true;
        KeepAlive = true;
        ThrottleInterval = 10;
        # Terminals and jobs (twodb-holder) go on when the worker is updated.
        AbandonProcessGroup = true;
        ProcessType = "Interactive";
        StandardErrorPath = "/Users/${config.username}/Library/Logs/twodb-worker.log";
      };
    };
}
