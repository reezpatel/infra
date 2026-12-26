{ inputs, ... }:
{
  # two-runner — the Dispatch machine-side agent (Go, apps/two-runner in the
  # twodb repo). Runs ALONGSIDE the old twodb-runner module (separate option
  # namespace: services.two-runner vs services.twodb-runner).
  #
  # One instance runs on every host that imports this module: two-runner-2 ->
  # trinity's Dispatch gateway (http://trinity.lan.nb:6422). The first one, for
  # slayer's old gateway (:6400), is gone together with that gateway. The name
  # stays, so that no machine loses its runner key.
  #
  # Upstream's `services.two-runner` stays disabled; we only use its options
  # (package, name, extraPackages, ...). The unit is our own, with the state
  # dir /var/lib/two-runner-2 (macOS: ~/.two-runner-2).
  #
  # Enrollment: ONE shared enrollment token (Dispatch → Enrollment tokens) in
  # an age file holding the bare `twodbenroll_…` token.
  # It is only used until a machine has its own runner key; the first connect
  # mints a per-runner key persisted in the state dir, so the token can stay
  # in config without creating duplicates. Rotate:
  #   agenix -e secerts/twodb-enroll-2.age
  #
  # The dial-out is a single outbound WebSocket — nothing inbound is opened.
  flake.modules.nixos.two-runner =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      resolveDesktopPaths =
        name:
        let
          paths =
            lib.concatMap (
              profile:
              map (suffix: profile + suffix) (config.environment.profileRelativeSessionVariables.${name} or [ ])
            ) config.environment.profiles
            ++ (lib.toList (config.environment.sessionVariables.${name} or [ ]));
        in
        lib.concatStringsSep ":" (
          map (
            path:
            builtins.replaceStrings
              [
                "$HOME"
                "$USER"
                (builtins.concatStringsSep "" [
                  "$"
                  "{"
                  "XDG_STATE_HOME"
                  "}"
                ])
              ]
              [
                "/home/${config.username}"
                config.username
                "/home/${config.username}/.local/state"
              ]
              path
          ) paths
        );
    in
    {
      imports = [ inputs.twodb.nixosModules.two-runner ];

      # Chrome-per-space for the Toolkit "Chrome host" connector (two-runner's
      # --browsers capability). Applies to two-runner-2 (the trinity gateway).
      options.services.two-runner.browsers = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            Let two-runner-2 host one headed Chromium-compatible browser per
            TwoDB space (Xvfb, openbox, x11vnc and noVNC for take-over,
            Browser MCP via Node). Needs roughly 1 GB RAM per active space.
          '';
        };
        browserPackage = lib.mkOption {
          type = lib.types.package;
          default = pkgs.chromium;
          defaultText = lib.literalExpression "pkgs.chromium";
          description = ''
            Browser used for isolated TwoDB spaces. Chromium is the default;
            Helium also supports unpacked extensions and Browser MCP pairing.
            Branded Google Chrome 137+ does not support --load-extension.
          '';
        };
      };

      config = {
        # Keep the selected browser available to the user as well as in the
        # runner's private service PATH (including its desktop launcher).
        environment.systemPackages = lib.optional config.services.two-runner.browsers.enable config.services.two-runner.browsers.browserPackage;

        # Root-owned (agenix default): the unit reads it via systemd
        # LoadCredential, so no chown to the service user is needed.
        age.secrets.twodb-enroll-2 = {
          file = ../../../secerts/twodb-enroll-2.age;
          mode = "0400";
        };

        # Pin explicitly — upstream's default derives the package from
        # pkgs.stdenv.hostPlatform; same reasoning as twodb-runner.
        services.two-runner.package = lib.mkDefault inputs.twodb.packages.${pkgs.stdenv.hostPlatform.system}.two-runner;

        # Runs as the primary user, with the real HOME, so Dispatch commands see
        # the normal project tree, dotfiles, ~/.ssh and nix profiles.
        systemd.services.two-runner-2 = {
          description = "TwoDB Dispatch runner (trinity gateway)";
          wantedBy = [ "multi-user.target" ];
          after = [
            "network-online.target"
            "netbird-default.service"
          ];
          wants = [ "network-online.target" ];
          path =
            with pkgs;
            [
              bashInteractive
              coreutils
              findutils
              gnugrep
              gnused
              git
            ]
            ++ lib.optionals config.services.two-runner.browsers.enable [
              config.services.two-runner.browsers.browserPackage
              nodejs_24
              xorg-server # Xvfb
              openbox
              x11vnc
              python3Packages.websockify
              novnc
            ];
          environment = {
            HOME = "/home/${config.username}";
            USER = config.username;
            LOGNAME = config.username;
          }
          // lib.optionalAttrs config.services.two-runner.browsers.enable {
            TWO_RUNNER_BROWSERS = "true";
            TWO_RUNNER_BROWSER_BIN = lib.getExe config.services.two-runner.browsers.browserPackage;
            TWO_RUNNER_NOVNC_DIR = "${pkgs.novnc}/share/webapps/novnc";
            # Desktop resource paths come from NixOS's configured profiles,
            # but a non-login systemd unit does not source /etc/profile or PAM.
            # Expand them here rather than leaving literal $HOME/$USER values.
            XDG_DATA_DIRS = resolveDesktopPaths "XDG_DATA_DIRS";
            XDG_CONFIG_DIRS = resolveDesktopPaths "XDG_CONFIG_DIRS";
            GTK_A11Y = "none";
            NO_AT_BRIDGE = "1";
          };
          serviceConfig = {
            ExecStart = lib.escapeShellArgs [
              "${config.services.two-runner.package}/bin/two-runner"
              "--gateway"
              "http://trinity.lan.nb:6422"
              "--name"
              config.networking.hostName
              "--state"
              "/var/lib/two-runner-2"
              "--enroll-file"
              "%d/enroll"
            ];
            LoadCredential = "enroll:${toString config.age.secrets.twodb-enroll-2.path}";
            User = config.username;
            Group = "users";
            StateDirectory = "two-runner-2";
            StateDirectoryMode = "0700";
            Restart = "always";
            RestartSec = "5s";
          };
        };

        # The runner executes Dispatch commands as the primary user, so it needs
        # the docker group to use `docker` (e.g. the Toolkit doc-converter connector
        # runs a container on the runner). dockerd itself comes from
        # the `server` aspect / host config; the group is only granted when it
        # is enabled.
        users.users.${config.username}.extraGroups =
          lib.optional config.virtualisation.docker.enable "docker";
      };
    };

  flake.modules.darwin.two-runner =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.two-runner;
      browsers = config.services.two-runner.browsers;
      # State dir of two-runner-2 (trinity gateway).
      stateDir2 = "/Users/${config.username}/.two-runner-2";
    in
    {
      imports = [
        inputs.twodb.darwinModules.two-runner
        ({ lib, ... }: {
          options.services.two-runner.browsers = {
            enable = lib.mkEnableOption "one browser per TwoDB space on two-runner-2";
            browserPackage = lib.mkOption {
              type = lib.types.nullOr lib.types.package;
              default = null;
              description = ''
                Chromium-compatible browser for isolated spaces (for example,
                inputs.helium.packages.aarch64-darwin.helium). Must support
                --load-extension; branded Google Chrome 137+ does not.
              '';
            };
          };
        })
      ];

      # Chrome-per-space (Toolkit "Chrome host"). EXPERIMENTAL on macOS: the
      # browser runs in the logged-in GUI session, so it works only while the
      # Mac is awake and logged in. Branded Chrome 137+ cannot load the Browser
      # MCP extension; use browserPackage = inputs.helium... (or another
      # Chromium build that can). The package is also installed in Nix Apps.

      # No LoadCredential on launchd: the daemon reads the file directly as
      # its UserName, so the secret must be owned by that user.
      age.secrets.twodb-enroll-2 = {
        file = ../../../secerts/twodb-enroll-2.age;
        owner = config.username;
        mode = "0400";
      };

      assertions = [
        {
          assertion = !browsers.enable || browsers.browserPackage != null;
          message = "services.two-runner.browsers.browserPackage must be set on macOS (e.g. Helium)";
        }
      ];

      environment.systemPackages = lib.optional (
        browsers.enable && browsers.browserPackage != null
      ) browsers.browserPackage;

      # Without its tests: the build sandbox of macOS hides the host name, so
      # TestCollectHostStats always fails there. The program itself is fine.
      services.two-runner.package = lib.mkDefault (
        inputs.twodb.packages.${pkgs.stdenv.hostPlatform.system}.two-runner.overrideAttrs { doCheck = false; }
      );

      # Run as a launchd USER AGENT, not the upstream system daemon.
      #
      # System daemons live outside the GUI login session and cannot read the
      # user's login keychain, so tools Dispatch runs (gh, git credential
      # helpers, ...) that keep tokens there fail. A user agent runs in the
      # Aqua session, which unlocks the keychain at login — same reasoning and
      # pattern as twodb-runner. It also avoids the daemon's /var/log problem
      # (root:wheel 755, so a non-root UserName can't open its log: EX_CONFIG).
      launchd.user.agents.two-runner-2.serviceConfig = {
        Label = "dev.twodb.two-runner-2";
        ProgramArguments = [
          "${cfg.package}/bin/two-runner"
          "--gateway"
          "http://trinity.lan.nb:6422"
          "--name"
          cfg.name
          "--state"
          stateDir2
          "--enroll-file"
          (toString config.age.secrets.twodb-enroll-2.path)
        ]
        ++ cfg.extraArgs;
        EnvironmentVariables =
          lib.optionalAttrs browsers.enable (
            {
              TWO_RUNNER_BROWSERS = "true";
            }
            // lib.optionalAttrs (browsers.browserPackage != null) {
              TWO_RUNNER_BROWSER_BIN = lib.getExe browsers.browserPackage;
            }
          )
          // {
            # Real $HOME is kept so tools find ~/.config/gh, ~/.gitconfig, the
            # keychain, etc.
            PATH = lib.concatStringsSep ":" [
              (lib.makeBinPath (
                with pkgs;
                [
                  bashInteractive
                  coreutils
                  findutils
                  gnugrep
                  gnused
                  git
                ]
                ++ cfg.extraPackages
                ++ lib.optionals browsers.enable [ nodejs_24 ]
              ))
              "/etc/profiles/per-user/${config.username}/bin"
              "/run/current-system/sw/bin"
              "/opt/homebrew/bin"
              "/usr/local/bin"
              "/usr/bin"
              "/bin"
              "/usr/sbin"
              "/sbin"
            ];
          };
        RunAtLoad = true;
        KeepAlive = true;
        # The state dir is user-owned 0700 (see activation script below).
        StandardOutPath = "${stateDir2}/two-runner.log";
        StandardErrorPath = "${stateDir2}/two-runner.log";
      };

      # User-owned 0700, so the agent can write its runner key + log there.
      system.activationScripts.postActivation.text = lib.mkAfter ''
        mkdir -p ${lib.escapeShellArg stateDir2}
        chmod 700 ${lib.escapeShellArg stateDir2}
        chown ${lib.escapeShellArg config.username} ${lib.escapeShellArg stateDir2}
      '';
    };
}
