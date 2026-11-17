{...}: {
  # socksd — single-purpose SSH account for SOCKS5 access to slayer-reachable
  # networks (e.g. the chisel R:socks listener on 1080, or the mesh). Made for
  # the corp-managed Mac where unsigned binaries (chisel client) are blocked:
  # macOS ships OpenSSH, so the Mac only needs `ssh -D`.
  #
  # Lockdown model (defense in depth):
  #   - key-only auth (fleet sshd already sets PasswordAuthentication=false;
  #     the key is a dedicated pair — slayer-hostkey-encrypted, below)
  #   - shell is nologin: even if the sshd Match block were lost, no login
  #   - Match User socksd: ForceCommand internal-sftp (a no-op builtin that
  #     never touches a shell) + AllowTcpForwarding=remote + no PTY/agent/X11/
  #     local-forwarding/tunnel. Only `ssh -R` (reverse SOCKS) survives.
  #   - not in wheel, no sudo, immutable-ish: nothing to escalate with
  #
  # One-time setup:
  #   ssh-keygen -t ed25519 -f /tmp/socksd -N '' -C socksd-socks-only
  #   cat /tmp/socksd.pub   → paste into authorizedKeys below
  #   agenix -e secerts/socksd-id-ed25519.age   → paste the PRIVATE key
  # Usage (on the remote Mac — reverse-publish a SOCKS proxy onto slayer:
  #     ssh -i socksd-key -N -R 1080:127.0.0.1:1080 socksd@147.93.171.18 -p 7272 &
#       + separately a local -D 1080 on the Mac (ssh can't reverse-publish
#       a dynamic SOCKS directly — it needs a local listener to forward to)
  #   curl --socks5-hostname localhost:1080 http://internal-host/  → exits via the Mac
  flake.modules.nixos.socksd = {
    lib,
    pkgs,
    config,
    ...
  }: {
    age.secrets.socksd-id-ed25519 = {
      file = ../../../secerts/socksd-id-ed25519.age;
      # Only the box's admin should hold the private key locally; the Mac
      # gets a copy out-of-band.
      owner = config.username;
      mode = "0400";
    };

    users.users.socksd = {
      isSystemUser = true;
      group = "socksd";
      # nologin shell (set again below; also absent from /etc/shells)
      openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAII9bePwTSJ6Dhxv+aU+yupA1rhLLcGG2N3EX9rQ9nrAH socksd-socks-only"
      ];
    };
    users.groups.socksd = {};
    # nologin shell (not in /etc/shells — also blocks any PAM shell fallback)
    users.users.socksd.shell = "${pkgs.util-linux}/bin/nologin";

    services.openssh.extraConfig = ''
      Match User socksd
        ForceCommand internal-sftp
        AllowTcpForwarding remote
        PermitListen 127.0.0.1:1080
        AllowStreamLocalForwarding no
        AllowAgentForwarding no
        PermitTTY no
        PermitTunnel no
        X11Forwarding no
        PermitUserRC no
        PasswordAuthentication no
    '';
  };
}

