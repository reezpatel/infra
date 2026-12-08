{inputs, ...}: {
  # Owns its own external dependency: hosts get nix-homebrew simply by
  # importing this module.
  flake.modules.darwin.homebrew = {
    config,
    lib,
    ...
  }: {
    imports = [inputs.nix-homebrew.darwinModules.nix-homebrew];

    homebrew = {
      enable = true;

      global.autoUpdate = true;
      greedyCasks = true;

      enableBashIntegration = true;
      enableZshIntegration = true;
    };

    nix-homebrew = {
      user = config.username;

      enable = true;
      taps = {
        "homebrew/homebrew-core" = inputs.homebrew-core;
        "homebrew/homebrew-cask" = inputs.homebrew-cask;
        "homebrew/homebrew-bundle" = inputs.homebrew-bundle;
        "edouard-claude/homebrew-tap" = inputs.homebrew-edouard-claude-tap;
        "netbirdio/homebrew-tap" = inputs.homebrew-netbirdio-tap;
        "deskflow/homebrew-tap" = inputs.homebrew-deskflow-tap;
      };
      mutableTaps = true;
      autoMigrate = true;
    };

    # Repair a stale layout from when this module had `mutableTaps = false`
    # (until 2026-09-22). In that mode nix-homebrew symlinks
    # /opt/homebrew/Library/Taps -> /nix/store/...-taps-env, which is read-only.
    # Switching to mutableTaps = true does NOT remove that symlink: the module
    # only checks each individual tap dir, so every `mkdir Taps/<ns>` and every
    # `brew update`/tap fails with "could not create leading directories of
    # /opt/homebrew/Library/Taps/...". Replace a store-pointing Taps symlink
    # with a real directory before nix-homebrew's setup runs; it then rsyncs
    # the flake taps into it. Idempotent (no-op once Taps is a real dir).
    system.activationScripts.setup-homebrew.text = lib.mkBefore ''
      if [[ -L /opt/homebrew/Library/Taps ]] && readlink /opt/homebrew/Library/Taps | grep -q '^/nix/store/'; then
        echo "nix-homebrew: replacing stale store symlink /opt/homebrew/Library/Taps with a mutable directory..." >&2
        rm /opt/homebrew/Library/Taps
        mkdir -p /opt/homebrew/Library/Taps
        chown -R "${config.username}":admin /opt/homebrew/Library/Taps
      fi
    '';
  };
}
