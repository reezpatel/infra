{...}: {
  # Chisel reverse-tunnel server — runs on slayer, public on :9911.
  #
  # Remote machines behind NAT/VPN (e.g. a Mac on a corp VPN) dial OUT to
  # slayer and register reverse forwards; you then reach the machine (and
  # through it, the internal network) via ports on slayer.
  #
  # Auth: `--authfile` is the only supported way to source credentials from
  # a file (chisel's --auth flag takes the raw string on the command line,
  # which would leak via the world-readable /nix/store + /proc cmdline — so
  # the secret goes in an agenix file instead). Reuses the
  # previously-reserved `frp-token.age` secret; chisel 1.13 wants JSON:
  #   {"mac:<password>": [""]}
  # ("" = allow all remotes incl. R:socks — SOCKS no longer bypasses ACLs)
  # (regenerate with: agenix -e secerts/frp-token.age)
  #
  # Client (on the remote Mac):
  #   chisel client --auth mac:<same-password> https://147.93.171.18:9911 \
  #     R:2222:127.0.0.1:22      # reverse-forward the Mac's sshd onto slayer
  #     R:socks                  # or: SOCKS5 proxy into the Mac's network
  # (default port is TLS/HTTPS; `--tls-key`/`--tls-cert` are left unset so
  # chisel serves with its built-in self-signed cert — add `--fingerprint`
  # on the client, or wire in a real cert, if MITM-resistance is needed.)
  #
  # Then from here:  ssh -J slayer -p 2222 <macuser>@localhost
  # or proxy:        ssh -L 1080:127.0.0.1:1080 slayer
  #
  # Server-side forwarded ports bind to 0.0.0.0 but are NOT opened on the
  # public interface (only nb-default, below) — reach them via the mesh or
  # an `ssh -L` hop, exactly like postgres/memgraph.
  flake.modules.nixos.chisel = {
    lib,
    pkgs,
    config,
    ...
  }: {
    # Root-owned (agenix default): the unit reads it via systemd
    # LoadCredential, so no chown to a service user is needed (same pattern
    # as two-runner). NOTE: do NOT add DynamicUser to the unit — the agenix
    # path (/run/agenix/*, root:0400) would be unreadable, which is what
    # made the first activation fail.
    age.secrets.chisel-authfile = {
      file = ../../../secerts/frp-token.age;
      mode = "0400";
    };

    systemd.services.chisel = {
      description = "Chisel reverse tunnel server";
      after = ["network-online.target"];
      wants = ["network-online.target"];
      wantedBy = ["multi-user.target"];
      serviceConfig = {
        # systemd copies the root-owned secret into the unit's private creds
        # dir; chisel reads it via the %d specifier (resolves to
        # $CREDENTIALS_DIRECTORY).
        LoadCredential = "authfile:${config.age.secrets.chisel-authfile.path}";
        ExecStart = lib.concatStringsSep " " [
          (lib.getExe' pkgs.chisel "chisel")
          "server"
          "--port 9911"
          "--reverse"
          "--authfile %d/authfile"
        ];
        Restart = "always";
        RestartSec = "5s";
      };
    };

    # Control port is public (the whole point — clients dial in from
    # arbitrary NATs); forwarded ports stay mesh-only.
    networking.firewall.allowedTCPPorts = [9911];
    networking.firewall.interfaces."nb-default".allowedTCPPortRanges = [
      {
        from = 1024;
        to = 65535;
      }
    ];
  };
}

