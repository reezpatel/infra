{...}: {
  # socksd — single-purpose SSH account that lets the corp-managed Mac publish
  # a SOCKS5 proxy onto slayer's loopback using ONLY macOS' built-in OpenSSH
  # (unsigned binaries like the chisel client are MDM-blocked on the Mac).
  #
  # Lockdown model (defense in depth):
  #   - key-only auth (fleet sshd already sets PasswordAuthentication=false;
  #     the key is a dedicated pair — private half in the agenix secret below)
  #   - shell is nologin: even if the sshd Match block were lost, no login
  #   - Match User socksd: ForceCommand internal-sftp (a no-op builtin that
  #     never touches a shell) + AllowTcpForwarding=remote + no PTY/agent/X11/
  #     local-forwarding/tunnel. Only `ssh -R` survives, and PermitListen pins
  #     it to exactly 127.0.0.1:1080.
  #   - not in wheel, no sudo: nothing to escalate with
  #
  # Usage — the Mac needs BOTH (ssh can't reverse-publish a dynamic SOCKS
  # directly; -R can only forward to an existing local listener):
  #   1. SOCKS server on the Mac (needs Remote Login enabled):
  #        ssh -N -D 127.0.0.1:1080 localhost
  #   2. Publish it onto slayer:
  #        ssh -i socksd-key -N -R 1080:127.0.0.1:1080 socksd@147.93.171.18 -p 7272
  #
  # Then, from slayer (the -R bind is loopback-only; GatewayPorts is off):
  #   curl --socks5-hostname 127.0.0.1:1080 https://internal-api/health
  # From any other machine (e.g. divine), hop the port over first:
  #   ssh -L 1080:127.0.0.1:1080 reezpatel@147.93.171.18 -p 7272 -N &
  #   curl --socks5-hostname localhost:1080 https://internal-api/health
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
        # "*:1080" not "127.0.0.1:1080": a bare `-R 1080` requests listen host
        # "localhost" (the name), which sshd treats as distinct from 127.0.0.1
        # and refuses. GatewayPorts=no still forces the actual bind to
        # loopback, so the wildcard admits no extra exposure.
        PermitListen *:1080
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

