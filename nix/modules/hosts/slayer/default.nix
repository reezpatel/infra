# slayer — Contabo VPS: NetBird control plane, public databases, twodb server.
{
  inputs,
  self,
  ...
}: {
  flake.nixosConfigurations.slayer = inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";

    modules = with self.modules.nixos; [
      base

      # Features
      netbird-server

      # Services
      postgresql
      two-runner
      twodb-worker
      komodo-core
      chisel
      socksd

      # Host-specific
      ./_hardware-configuration.nix
      ./_networking.nix

      # Identity + VPS tuning
      ({config, ...}: {
        hostname = "slayer";

        # Slayer hosts the :6400 Dispatch gateway itself; it only needs the
        # trinity-gateway runner (two-runner-2), not the primary instance.
        services.two-runner.primary.enable = false;

        # app.twodb.io -> the TwoDB v4 server, the Komodo stack "twodb". It
        # binds 4000 to slayer's NetBird IP, NOT loopback. 4000 is NOT opened
        # in the firewall: people come in through nginx on 443. nginx answers
        # 502 while that stack is stopped.
        #
        # The old server (twodb-server on 3001) and its memgraph no longer run
        # here. Their data is still on disk: postgres database `twodb` and
        # podman volume `memgraph-data`.
        services.nginx.virtualHosts."app.twodb.io" = {
          forceSSL = true;
          useACMEHost = "twodb.io";
          locations."/" = {
            proxyPass = "http://100.69.219.240:4000";
            proxyWebsockets = true;
            extraConfig = ''
              proxy_set_header Host $host;
              proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
              proxy_set_header X-Forwarded-Host $host;
              proxy_set_header X-Forwarded-Proto https;
              proxy_read_timeout 86400s;
              proxy_send_timeout 86400s;
              client_max_body_size 4096m;
              proxy_request_buffering off;
            '';
          };
        };

        # calls.twodb.io -> LiveKit, for the calls of Cord. Its container is in
        # the Komodo stack "twodb", with host networking, and listens for
        # signalling on 7880 of slayer's NetBird IP only. Sound and picture do
        # not go through nginx: UDP 7882, or TCP 7881 where UDP is blocked.
        services.nginx.virtualHosts."calls.twodb.io" = {
          forceSSL = true;
          useACMEHost = "twodb.io";
          locations."/" = {
            proxyPass = "http://100.69.219.240:7880";
            proxyWebsockets = true;
            extraConfig = ''
              proxy_set_header Host $host;
              proxy_read_timeout 86400s;
              proxy_send_timeout 86400s;
            '';
          };
        };
        networking.firewall.allowedUDPPorts = [ 7882 ];
        networking.firewall.allowedTCPPorts = [ 7881 ];

        monitoring.client.lokiUrl = "http://100.64.0.14:3100/loki/api/v1/push";

        # Scratch space owned by the admin user.
        systemd.tmpfiles.rules = [
          "d /data 0755 ${config.username} users -"
        ];

        # Wildcard cert for *.twodb.io via Cloudflare DNS-01 (moved here from
        # the removed twodb-apps module). Any *.twodb.io vhost can use it via
        # `useACMEHost = "twodb.io"`. (security.acme.acceptTerms/defaults.email
        # come from the netbird-server module.)
        age.secrets.cloudflare-dns-token.file = ../../../../secerts/cloudflare-dns-token.age;
        age.secrets.cloudflare-dns-token-unpatch.file = ../../../../secerts/cloudflare-dns-token-unpatch.age;
        security.acme.certs."twodb.io" = {
          domain = "*.twodb.io";
          extraDomainNames = [ "twodb.io" ];
          dnsProvider = "cloudflare";
          environmentFile = config.age.secrets.cloudflare-dns-token.path;
          group = config.services.nginx.group;
        };

        # Wildcard cert for the unpatch.io zone: *.unpatch.io (which also
        # covers the apex's subdomains incl. pages.unpatch.io) plus the apex
        # and *.pages.unpatch.io (TwoDB Console on trinity, vhost below).
        # NOTE: no bare "pages.unpatch.io" here — *.unpatch.io already covers
        # it, and Let's Encrypt rejects an order that lists both ("Domain
        # name "pages.unpatch.io" is redundant with a wildcard domain in the
        # same request").
        # Cloudflare Universal SSL only covers one level (*.unpatch.io), so
        # *.pages.unpatch.io needs its own cert and the DNS records are
        # grey-cloud, with nginx terminating TLS. Uses its own token
        # (cloudflare-dns-token-unpatch): the twodb.io token has no access to
        # the unpatch.io zone.
        security.acme.certs."unpatch.io" = {
          domain = "*.unpatch.io";
          extraDomainNames = [
            "unpatch.io"
            "*.pages.unpatch.io"
          ];
          dnsProvider = "cloudflare";
          environmentFile = config.age.secrets.cloudflare-dns-token-unpatch.path;
          # Check propagation against a public resolver; slayer's local
          # systemd-resolved (127.0.0.53) never saw the _acme-challenge TXT.
          dnsResolver = "1.1.1.1:53";
          group = config.services.nginx.group;
        };

        # Dispatch gateway (:6400) for two-runner agents on the NetBird mesh
        # (http://slayer.lan.nb:6400). Mesh-only — never on the public NIC;
        # Macs and humans go through nginx on 443.
        networking.firewall.interfaces."nb-default".allowedTCPPorts = [
          6400
          # Second postgres instance (already bound to slayer's NetBird IP),
          # mesh-only — alongside the host postgres on 5432 (postgresql module).
          5439
        ];

        # Default catch-all: everything that isn't an explicitly named vhost
        # (app.twodb.io → TwoDB v4, s3.unpatch.io → RustFS, nb/id.coupletruffle.com
        # → netbird) lands here and is proxied to 127.0.0.1:6400. nginx
        # prefers exact server_name matches, so those domains keep their
        # routing.
        services.nginx.virtualHosts."catch-all" = {
          default = true;
          forceSSL = true;
          # Wildcard *.twodb.io cert (DNS-01, above) — no per-host HTTP-01.
          useACMEHost = "twodb.io";
          locations."/" = {
            proxyPass = "http://127.0.0.1:6400";
            proxyWebsockets = true;
            # Pass the original Host through (nginx's default is the
            # proxy_pass target, i.e. Host: 127.0.0.1:6400 — useless to a
            # multi-domain app) plus the usual forwarded trio. These must
            # live HERE at location level: proxyWebsockets already sets
            # Upgrade/Connection headers, and nginx only inherits
            # proxy_set_header from outer blocks when the location sets
            # none of its own.
            extraConfig = ''
              proxy_set_header Host $host;
              proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
              proxy_set_header X-Forwarded-Host $host;
              proxy_set_header X-Forwarded-Proto https;
              proxy_read_timeout 86400s;
              proxy_send_timeout 86400s;
            '';
          };
        };

        # TwoDB Console on trinity: unpatch.io, *.unpatch.io and
        # *.pages.unpatch.io -> http://trinity.lan.nb:6422 over the NetBird
        # mesh. Host is passed through unchanged — the console is configured
        # for twodb.unpatch.io and may route subdomains itself.
        #
        # `proxy_pass` uses a VARIABLE so nginx resolves trinity.lan.nb at
        # request time through `services.nginx.resolver` (the NetBird mesh
        # DNS), instead of once at startup via the system resolver. That
        # matters here: the name has both an A (100.69.180.246, reachable) and
        # a dead IPv6 ULA record, and a static proxy_pass would pin whichever
        # it happened to load first. With a variable nginx tries all
        # addresses and skips the unreachable one.
        services.nginx.resolver.addresses = [
          "100.69.219.240:53"
          "[fd2b:d02c:977e:54a9:1b29:c967:94a3:fde]:53"
        ];
        services.nginx.resolver.valid = "60s";

        # RustFS (trinity's S3) as s3.unpatch.io -> http://trinity.lan.nb:9000.
        # Path-style addressing (https://s3.unpatch.io/<bucket>/<key>), Host
        # preserved unchanged (SigV4 signs the Host header), body streaming
        # unbuffered so large PUTs go straight through to RustFS.
        #
        # Exact server_name wins over the `*.unpatch.io` wildcard below, so
        # S3 traffic never touches the console.
        services.nginx.virtualHosts."s3.unpatch.io" = {
          forceSSL = true;
          useACMEHost = "unpatch.io";
          locations."/" = {
            proxyPass = "$rustfs_upstream";
            extraConfig = ''
              set $rustfs_upstream http://trinity.lan.nb:9000;
              proxy_set_header Host $host;
              proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
              proxy_set_header X-Forwarded-Proto https;
              proxy_read_timeout 86400s;
              proxy_send_timeout 86400s;
              # Matches the console's object backstop (DEFAULT_STORAGE_MAX_OBJECT_BYTES, 20 GiB):
              # anything the console agrees to presign must also fit through here.
              client_max_body_size 20480m;
              proxy_request_buffering off;
            '';
          };
        };

        services.nginx.virtualHosts."unpatch.io" = {
          serverAliases = [
            "*.unpatch.io"
            "*.pages.unpatch.io"
            "pages.unpatch.io"
          ];
          forceSSL = true;
          useACMEHost = "unpatch.io";
          locations."/" = {
            # Variable (not a literal host) so nginx resolves trinity.lan.nb
            # per request through the resolver above.
            proxyPass = "$trinity_upstream";
            proxyWebsockets = true;
            extraConfig = ''
              set $trinity_upstream http://trinity.lan.nb:6422;
              proxy_set_header Host $host;
              proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
              proxy_set_header X-Forwarded-Host $host;
              proxy_set_header X-Forwarded-Proto https;
              proxy_read_timeout 86400s;
              proxy_send_timeout 86400s;
              client_max_body_size 4096m;
              proxy_request_buffering off;
            '';
          };
        };
      })
    ];
  };
}
