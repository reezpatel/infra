let
  user1 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINulqFShpHuaL3ngPQ9/tvxYNwYbsNEAsImMEMi7CKq8";

  vixen = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIH7s63dj6iFQWPXx7fue8u20uBGhNPuQa42BkOAfHV5A";
  divine = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIH9ksh2iBB268LT9xO88448WRKcAd7GzPb3Zc02tQKAv";
  luffy = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIC7AvUYoeuj82EzveXi06zzDRgBiJujjpVbx+QIbPtfI";
  slayer = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHcq+2xoMBxwrYB/7TL2C9TpdNBeAjSfnthTsaK8MVDk";
  trinity = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIHIG8bZ8l2+scXENBHqLDaSqUWerl3yylUoTy6iSh87";
  muse = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJhPJ2G4JeyE5Dk/IR3bU/XsxpySTn47UPhnvdUpPSd8";

  rpi1 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMW+jVaH/CTeLW+F2gP4dskl99G77JEH/yjT/+WhRHVo";
  rpi2 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAYJ/TR5rzkLd+exqX0Cc+DN2tUAHpRfs1/2YkfR4PXO";
  rpi3 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMXpSE3oy/yGyPjGyAYAxD5xpfTsqK8oY3L9gVs6Mhlf";
  rpi4 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKRuDRGTyWdDKpLRWSaigxRBys6v2KX++gBdq/7G82Kx";
  rpi5 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIpenGWpYDxkqDK7+20aPu1Q8Q4gaQA5hBiiSZ8tLx1f";
  rpi6 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOtn8IWY7V+CGQU2icQwcg9B59cPRheW0eOaL09pQ0Gj";

  ace = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIG9wquTRSKBWywElJnndnbzNTnRcVLYCWCOOUlooAWCC";
  divergent = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBJCrqSJN0GPdR8FUYsBNmexaOu/+D8Rmx19nIhZE6jq";
  atomata = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIH/Bro4DGNIOzffDNTA05+H2FsXg77251+r7Bm//qfGm";

  all = [
    user1
    muse
    vixen
    divine
    luffy
    slayer
    trinity
    rpi1
    rpi2
    rpi3
    rpi4
    rpi5
    rpi6
    ace
    divergent
    atomata
  ];
in
{
  "dev-rsa.age".publicKeys = all;
  "ppd-rsa.age".publicKeys = all;
  "private-func.age".publicKeys = all;
  "samba-password.age".publicKeys = all;
  "stash-jwt-key.age".publicKeys = all;
  "stash-session-key.age".publicKeys = all;
  "stash-password.age".publicKeys = all;
  "forgejo-runner-token.age".publicKeys = all;
  "forgejo-password.age".publicKeys = all;
  "frp-token.age".publicKeys = all;
  "socksd-id-ed25519.age".publicKeys = all;
  "webdav-password.age".publicKeys = all;
  "opencode-auth.age".publicKeys = all;

  # NetBird (mesh clients + control plane on slayer)
  "netbird-setup-key.age".publicKeys = all;
  "netbird-management-encryption-key.age".publicKeys = [
    user1
    muse
    slayer
  ];
  "netbird-turn-secret.age".publicKeys = [
    user1
    muse
    slayer
  ];
  "netbird-turn-password.age".publicKeys = [
    user1
    muse
    slayer
  ];
  "pocket-id-encryption-key.age".publicKeys = [
    user1
    muse
    slayer
  ];

  # TwoDB server environment (BETTER_AUTH_SECRET) — consumed via
  # environmentFile by the native twodb-server systemd unit on slayer.
  "twodb-server-env.age".publicKeys = [
    user1
    slayer
  ];

  # Cloudflare API token (Zone.DNS edit on twodb.io) for the *.twodb.io
  # wildcard cert (lego DNS-01) on slayer — used by the nginx catch-all
  # vhost in the slayer host config. Content: CF_DNS_API_TOKEN=<token>
  "cloudflare-dns-token.age".publicKeys = [
    user1
    slayer
  ];

  # Cloudflare API token (Zone.DNS edit on unpatch.io) for the
  # *.pages.unpatch.io wildcard cert (lego DNS-01) on slayer — TwoPager sites
  # (SITES_DOMAIN). Content: CF_DNS_API_TOKEN=<token>
  "cloudflare-dns-token-unpatch.age".publicKeys = [
    user1
    slayer
  ];

  # Komodo Core initial admin password — consumed only on slayer via
  # KOMODO_INIT_ADMIN_PASSWORD_FILE; used once at startup to create the
  # admin user while the users collection is empty (a no-op afterwards).
  # Rotate in the UI after first login: agenix -e secerts/komodo-admin-password.age
  "komodo-admin-password.age".publicKeys = [
    user1
    slayer
  ];

  # TwoDB runner — ONE shared access key for all runners (Settings →
  # Runners in the twodb web UI, server on slayer). Replaces the old
  # per-machine twodb-node tokens. Rotate: agenix -e secerts/twodb-runner-key.age
  "twodb-runner-key.age".publicKeys = [
    user1
    muse
    vixen
    divine
    luffy
    trinity
    divergent
    ace
    atomata
    rpi1
    rpi2
    rpi3
    rpi4
    rpi5
  ];

  # two-runner (Dispatch agent) enrollment token — ONE shared token for every
  # machine (Dispatch → Enrollment tokens). The file is the bare
  # `twodbenroll_…` token, no KEY= prefix. Same host set as twodb-runner-key.
  # Rotate: agenix -e secerts/twodb-enroll.age
  "twodb-enroll.age".publicKeys = [
    user1
    muse
    vixen
    divine
    luffy
    trinity
    divergent
    ace
    atomata
    rpi1
    rpi2
    rpi3
    rpi4
    rpi5
  ];

  # Second two-runner instance (two-runner-2) — enrolls against the Dispatch
  # gateway on trinity (trinity.lan.nb:6422) with its own enrollment token.
  # Same host set as twodb-enroll. Rotate: agenix -e secerts/twodb-enroll-2.age
  "twodb-enroll-2.age".publicKeys = [
    user1
    muse
    vixen
    divine
    luffy
    trinity
    slayer
    divergent
    ace
    atomata
    rpi1
    rpi2
    rpi3
    rpi4
    rpi5
  ];

  # Komodo Server Onboarding Key — ONE shared key for every periphery agent
  # (Settings → Server Onboarding Keys in the Komodo UI on slayer). Lets each
  # host register itself as a Server on first outbound connect. The file is
  # the raw key, no KEY= prefix: agenix -e secerts/komodo-onboarding-key.age
  # Consumed by every NixOS host (periphery ships in the `base` aspect), so
  # `all` minus the darwin-only keys.
  "komodo-onboarding-key.age".publicKeys = all;

  # Netboot fleet push key — private half lives on the netbooted Pis
  # (agenix), public half in netboot-server.pushAuthorizedKeys on
  # divergent. Used by rpi-netboot's netboot-boot-push to upload each
  # node's own kernel/initrd/boot config to the TFTP tree.
  "netboot-push-key.age".publicKeys = [
    user1
    muse
    rpi1
    rpi2
    rpi3
    rpi4
    rpi5
    rpi6
  ];

  "grafana-secret-key.age".publicKeys = all;
  "grafana-admin-password.age".publicKeys = all;
  "home-assistant-token.age".publicKeys = all;
  "jellyfin-api-key.age".publicKeys = all;
  "rustdesk-id-ed25519.age".publicKeys = all;
  "secrets.age".publicKeys = all;
}
