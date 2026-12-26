{ inputs, ... }:
{
  # two-runner — the Dispatch machine-side agent (Go, apps/two-runner in the
  # twodb repo). Runs ALONGSIDE the old twodb-runner module (separate option
  # namespace: services.two-runner vs services.twodb-runner).
  #
  # TWO instances run on every host that imports this module:
  #
  #   two-runner    -> slayer's Dispatch gateway  (http://100.69.219.240:6400)
  #                    token: secerts/twodb-enroll.age
  #   two-runner-2  -> trinity's Dispatch gateway (http://trinity.lan.nb:6422)
  #                    token: secerts/twodb-enroll-2.age
  #
  # The first instance is optional: `services.two-runner.primary.enable = false;`
  # leaves only two-runner-2 (slayer does this — it hosts the :6400 gateway
  # itself and only needs the trinity runner). Defaults to on.
  #
  # The first is upstream's `services.two-runner` (unit two-runner.service,
  # state /var/lib/two-runner). The second is our own unit — upstream's module
  # is single-instance — built from the same settings, with its own state dir
  # (/var/lib/two-runner-2) so the two never share a minted runner key.
  #
  # Enrollment: each instance has ONE shared enrollment token (Dispatch →
  # Enrollment tokens) in an age file holding the bare `twodbenroll_…` token.
  # It is only used until a machine has its own runner key; the first connect
  # mints a per-runner key persisted in the state dir, so the token can stay
  # in config without creating duplicates. Rotate:
  #   agenix -e secerts/twodb-enroll.age      (instance 1)
  #   agenix -e secerts/twodb-enroll-2.age    (instance 2)
  #
  # Each dial-out is a single outbound WebSocket — nothing inbound is opened.
  #
  # Host-routing caveat for the gateways: Dispatch routes by Host header. A
  # dotted hostname is looked up as a *published-site* domain on slayer's
  # gateway ("Nothing here yet" 404, runner handshake fails), so instance 1
  # uses slayer's NetBird IP. Trinity's gateway (:6422) accepts the dotted
  # mesh name — verified: /apps/dispatch/api/runner-ws answers 401 (no key)
  # and upgrades with a valid enrollment token.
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

      # Opt-out for the first instance (see header). Declared here so hosts
      # can set it before the upstream module's `enable` is derived below.
      options.services.two-runner.primary.enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Run the primary two-runner instance (slayer gateway). Enabled by
          default; disable to run only two-runner-2 (trinity gateway).
        '';
      };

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

        # Root-owned (agenix default): the units read them via systemd
        # LoadCredential, so no chown to the service user is needed.
        age.secrets.twodb-enroll = lib.mkIf config.services.two-runner.primary.enable {
          file = ../../../secerts/twodb-enroll.age;
          mode = "0400";
        };
        age.secrets.twodb-enroll-2 = {
          file = ../../../secerts/twodb-enroll-2.age;
          mode = "0400";
        };

        # Instance 1 — only when primary.enable (slayer runs just two-runner-2).
        # The package/user/homeDir settings below are still evaluated when
        # disabled: two-runner-2 reads them to mirror instance 1.
        services.two-runner = {
          enable = config.services.two-runner.primary.enable;
          # Pin explicitly — upstream's default derives the package from
          # pkgs.stdenv.hostPlatform; same reasoning as twodb-runner.
          package = lib.mkDefault inputs.twodb.packages.${pkgs.stdenv.hostPlatform.system}.two-runner;
          # Mesh-direct: every NixOS host runs netbird-client, and slayer opens
          # 6400 on nb-default only. Plain http is fine — the mesh is encrypted.
          # NOTE: slayer's NetBird IP, NOT slayer.lan.nb — see the header.
          gateway = "http://100.69.219.240:6400";
          enrollTokenFile = config.age.secrets.twodb-enroll.path;
          after = [ "netbird-default.service" ];
          # Primary user (like twodb-runner) so Dispatch commands see the normal
          # project tree with normal ownership, instead of a sandboxed
          # `two-runner` user.
          user = config.username;
          group = "users";
          # Running as the login user: give HOME (and so every dispatched
          # command) the real home, not the stateDir sandbox — dotfiles,
          # ~/.ssh, nix profiles. Requires two-runner >= v0.9.18.
          homeDir = "/home/${config.username}";
        };

        # Instance 2 — same everything, different gateway/token/state. Runs as
        # a second systemd unit cloned from upstream's, because the upstream
        # module only defines `services.two-runner`.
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
        # is enabled. (Applies to both instances — same user.)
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
      # Instance 2 — trinity gateway, own state dir + token.
      stateDir2 = "/Users/${config.username}/.two-runner-2";

      # Shared launchd user-agent definition: one instance = one Label, one
      # state dir, one gateway, one token file.
      mkAgent =
        {
          label,
          gateway,
          stateDir,
          enrollFile,
          withBrowsers ? false,
        }:
        {
          serviceConfig = {
            # launchd's option is `Label` (capitalised) — the agent's plist label.
            Label = label;
            # Same invocation as upstream's daemon.
            ProgramArguments = [
              "${cfg.package}/bin/two-runner"
              "--gateway"
              gateway
              "--name"
              cfg.name
              "--state"
              stateDir
              "--enroll-file"
              (toString enrollFile)
            ]
            ++ cfg.extraArgs;
            EnvironmentVariables =
              lib.optionalAttrs withBrowsers (
                {
                  TWO_RUNNER_BROWSERS = "true";
                }
                // lib.optionalAttrs (browsers.browserPackage != null) {
                  TWO_RUNNER_BROWSER_BIN = lib.getExe browsers.browserPackage;
                }
              )
              // {
                # Real $HOME is kept (upstream points it at stateDir) so tools
                # find ~/.config/gh, ~/.gitconfig, the keychain, etc.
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
                    ++ lib.optionals withBrowsers [ nodejs_24 ]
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
            # stateDir is user-owned 0700 (see activation script below).
            StandardOutPath = "${stateDir}/two-runner.log";
            StandardErrorPath = "${stateDir}/two-runner.log";
          };
        };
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
      age.secrets.twodb-enroll = {
        file = ../../../secerts/twodb-enroll.age;
        owner = config.username;
        mode = "0400";
      };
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

      services.two-runner = {
        enable = true;
        # Without its tests: the build sandbox of macOS hides the host name, so
        # TestCollectHostStats always fails there. The program itself is fine.
        package = lib.mkDefault (
          inputs.twodb.packages.${pkgs.stdenv.hostPlatform.system}.two-runner.overrideAttrs { doCheck = false; }
        );
        # Macs are on the NetBird mesh too: same mesh-direct gateway as the
        # NixOS hosts (slayer opens 6400 on nb-default only). IP, not the
        # dotted slayer.lan.nb name — see the NixOS header.
        gateway = "http://100.69.219.240:6400";
        enrollTokenFile = config.age.secrets.twodb-enroll.path;
        user = config.username;
        # Default /var/lib/two-runner is unusual on macOS.
        homeDir = "/Users/${config.username}";
        stateDir = "/Users/${config.username}/.two-runner";
      };

      # Run as a launchd USER AGENT, not the upstream system daemon.
      #
      # System daemons live outside the GUI login session and cannot read the
      # user's login keychain, so tools Dispatch runs (gh, git credential
      # helpers, ...) that keep tokens there fail. A user agent runs in the
      # Aqua session, which unlocks the keychain at login — same reasoning and
      # pattern as twodb-runner. It also avoids the daemon's /var/log problem
      # (root:wheel 755, so a non-root UserName can't open its log: EX_CONFIG).
      #
      # Neutralise the upstream daemon so it never spawns (it would otherwise
      # fight the agent for the same runner key / state dir).
      launchd.daemons.two-runner.serviceConfig = {
        KeepAlive = lib.mkForce false;
        RunAtLoad = lib.mkForce false;
        ProgramArguments = lib.mkForce [ "/usr/bin/true" ];
      };

      launchd.user.agents.two-runner = mkAgent {
        label = "dev.twodb.two-runner";
        inherit (cfg) gateway stateDir;
        enrollFile = config.age.secrets.twodb-enroll.path;
      };

      launchd.user.agents.two-runner-2 = mkAgent {
        label = "dev.twodb.two-runner-2";
        gateway = "http://trinity.lan.nb:6422";
        stateDir = stateDir2;
        withBrowsers = browsers.enable;
        enrollFile = config.age.secrets.twodb-enroll-2.path;
      };

      # Upstream's activation script only creates services.two-runner.stateDir;
      # instance 2's state dir is ours to create (user-owned 0700, same as
      # upstream's), so the agent can write its runner key + log there.
      system.activationScripts.postActivation.text = lib.mkAfter ''
        mkdir -p ${lib.escapeShellArg stateDir2}
        chmod 700 ${lib.escapeShellArg stateDir2}
        chown ${lib.escapeShellArg config.username} ${lib.escapeShellArg stateDir2}
      '';
    };
}
