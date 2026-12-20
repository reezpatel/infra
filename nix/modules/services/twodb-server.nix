{ ... }:
{
  # TwoDB server — runs on slayer as a rootful podman oci-container
  # (ghcr.io/reezpatel/twodb:latest). Web UI at / + API under /api in one
  # process (port 3001); state in postgres + memgraph. The server applies
  # its own migrations on startup (kysely, in-image) — no separate step.
  #
  # Exposure:
  #   - Humans: nginx vhost https://app.twodb.io → services.twodb-server.publicUpstream
  #     (default 127.0.0.1:3001, ACME). Slayer repoints it at the Hub.
  #   - Runner agents: NetBird mesh only — port 3001 is opened exclusively on
  #     the nb-default interface, never publicly.
  #
  # Secrets (one time): BETTER_AUTH_SECRET goes in the environmentFile, not
  # the world-readable store:
  #   agenix -e secerts/twodb-server-env.age
  # with content:  BETTER_AUTH_SECRET=<openssl rand -hex 32>
  # (rootful podman reads the env-file as root, so default agenix root:0400
  # perms are fine.)
  #
  # Post-deploy (one time):
  #   1. Point app.twodb.io at slayer's public IP (147.93.171.18) so ACME
  #      can issue the cert.
  #   2. Open https://app.twodb.io — register a user, create an organization.
  #   3. Settings → Runners — create an access key per runner machine, then:
  #        agenix -e secerts/twodb-node-token-<host>.age
  #      and re-deploy that host.
  #
  # Note: the container image is NOT tied to the flake-locked twodb rev —
  # it tracks :latest. If the DB was ever migrated by newer code than the
  # running image (e.g. a stale :latest after a failed CI image build), the
  # server refuses to boot: "corrupted migrations: ... is missing".
  flake.modules.nixos.twodb-server =
    {
      config,
      lib,
      ...
    }:
    {
      options.services.twodb-server = {
        # Where nginx sends https://app.twodb.io. Default = this server
        # itself (3001, below). Slayer overrides it to the Hub container
        # (127.0.0.1:6531) once that is healthy — a one-line, reversible
        # cutover. Host header is passed through unchanged either way.
        publicUpstream = lib.mkOption {
          type = lib.types.str;
          default = "http://127.0.0.1:3001";
          description = "nginx proxy_pass target for the app.twodb.io vhost.";
        };

        # TLS for that vhost. Default: per-host ACME (HTTP-01). A host that
        # already holds a wildcard cert (slayer: *.twodb.io, DNS-01) sets
        # this to its name to reuse it instead of a second app.twodb.io order.
        acmeHost = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "security.acme.certs.<name> to reuse for the vhost; null = per-host ACME.";
        };
      };

      config = {
        # Holds BETTER_AUTH_SECRET (see header).
        age.secrets.twodb-server-env.file = ../../../secerts/twodb-server-env.age;

        # Requires podman, which the memgraph module (a hard dependency of
        # twodb anyway) already enables.
        virtualisation.oci-containers.containers.twodb-server = {
          image = "ghcr.io/reezpatel/twodb:latest";
          autoStart = true;
          # oci-containers hardcodes --pull=missing otherwise: once an image
          # is cached under :latest it is NEVER refreshed, silently running
          # stale code forever. "newer" re-pulls when the registry has a newer
          # :latest and falls back to the local cache when it's unreachable.
          pull = "newer";

          # Host networking: reach postgres/memgraph on host loopback and
          # publish 3001 directly — no port mapping needed. Exposure posture is
          # unchanged: the NixOS firewall only allows 3001 on nb-default and
          # humans go through nginx on 443.
          extraOptions = [
            "--network=host"
            "--health-cmd=curl -fsS http://localhost:3001/api/health || exit 1"
          ];

          environment = {
            # Postgres over its unix socket, bind-mounted into the container
            # (below), so the `local twodb twodb trust` pg_hba rule keeps
            # working with no password in the URL and no extra secret. The user
            # in the URL is explicit: with a userless URL the driver falls back
            # to the container's OS user (root) — a role that doesn't exist.
            TWODB_DATABASE_URL = "postgres://twodb@/twodb?host=/run/postgresql";
            # Memgraph runs on the same host (memgraph service module) and
            # publishes Bolt on loopback only; reachable via the host network.
            MEMGRAPH_URL = "bolt://127.0.0.1:7687";
            # Public origin (the nginx vhost below). better-auth issues session
            # cookies/magic links against it and passkeys bind to the rpID.
            BETTER_AUTH_URL = "https://app.twodb.io";
            PASSKEY_RP_ID = "app.twodb.io";
          };
          environmentFiles = [ config.age.secrets.twodb-server-env.path ];

          # Postgres unix socket inside the container (see TWODB_DATABASE_URL).
          volumes = [ "/run/postgresql:/run/postgresql" ];
        };

        # The oci-containers unit only waits for network-online; make sure the
        # databases are up first.
        systemd.services.podman-twodb-server = {
          after = [
            "postgresql.service"
            "memgraph.service"
          ];
        };

        services.postgresql = {
          ensureDatabases = [ "twodb" ];
          ensureUsers = [
            {
              name = "twodb";
              ensureDBOwnership = true;
            }
          ];
          authentication = ''
            local twodb twodb trust
          '';
        };

        # Runner agents only: reachable over the mesh, closed on the public
        # interface (humans go through nginx on 443).
        networking.firewall.interfaces."nb-default".allowedTCPPorts = [ 3001 ];

        services.nginx.virtualHosts."app.twodb.io" = {
          forceSSL = true;
          # Either reuse a host-provided wildcard cert or run per-host ACME.
          enableACME = config.services.twodb-server.acmeHost == null;
          useACMEHost = config.services.twodb-server.acmeHost;
          locations."/" = {
            proxyPass = config.services.twodb-server.publicUpstream;
            # Code sessions / runner + assistant sockets stream over websockets.
            proxyWebsockets = true;
            # Original Host + forwarded headers (nginx default would send
            # Host: 127.0.0.1:3001). At location level because
            # proxyWebsockets sets Upgrade/Connection, which stops nginx
            # inheriting headers from outer blocks.
            extraConfig = ''
              proxy_set_header Host $host;
              proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
              proxy_set_header X-Forwarded-Host $host;
              proxy_set_header X-Forwarded-Proto https;
              proxy_read_timeout 86400s;
              proxy_send_timeout 86400s;
              # Same envelope as the other slayer edge vhosts (unpatch.io): the
              # Hub takes uploads, and streaming them unbuffered avoids spooling
              # large bodies to disk on the edge.
              client_max_body_size 4096m;
              proxy_request_buffering off;
            '';
          };
        };
      };
    };
}

