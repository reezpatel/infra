{
  inputs = {
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    darwin = {
      url = "github:nix-darwin/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-homebrew.url = "github:zhaofengli-wip/nix-homebrew";
    homebrew-bundle = {
      url = "github:homebrew/homebrew-bundle";
      flake = false;
    };
    homebrew-core = {
      url = "github:homebrew/homebrew-core";
      flake = false;
    };
    homebrew-cask = {
      url = "github:homebrew/homebrew-cask";
      flake = false;
    };
    homebrew-edouard-claude-tap = {
      url = "github:edouard-claude/homebrew-tap";
      flake = false;
    };
    homebrew-netbirdio-tap = {
      url = "github:netbirdio/homebrew-tap";
      flake = false;
    };
    homebrew-deskflow-tap = {
      url = "github:deskflow/homebrew-tap";
      flake = false;
    };

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    import-tree.url = "github:vic/import-tree";

    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-unstable";

    # nix-update pinned to a flake release: nixpkgs' 1.16.0 passes the
    # *unmaterialized* store path from `nix flake metadata` (Nix ≥2.35 lazy
    # trees report the path without copying it) to builtins.getFlake, so
    # every `nix-update --flake` eval dies with "opening file
    # /nix/store/...-source/...: No such file or directory". v1.17.0 uses
    # `nix flake prefetch`, which copies. See upstream commit dcef4fd.
    nix-update = {
      url = "github:Mic92/nix-update/v1.17.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    agenix.url = "github:ryantm/agenix";

    twodb = {
      url = "github:reezpatel/twodb";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Deliberately NOT following our nixpkgs: moon's own pinned nixpkgs/crane/
    # rust-overlay are what its Cachix cache was built against — following
    # ours would change the derivation hash and force a from-source Rust build.
    moon.url = "github:moonrepo/moon";

    # Prebuilt upstream Rust toolchains (`rust-bin`) with extra std targets
    # (aarch64/armv7/i686/x86_64-linux-android) — nixpkgs' own rustc only
    # ships std for its host target. Pinned to the rev moon already locks.
    rust-overlay = {
      url = "github:oxalica/rust-overlay/7470661ba2b51156048af08464b82020223dc942";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    noctalia = {
      url = "github:noctalia-dev/noctalia";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    antigravity-nix = {
      url = "github:jacopone/antigravity-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    claude-code = {
      url = "github:sadjow/claude-code-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    codex-cli-nix = {
      url = "github:sadjow/codex-cli-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    pi = {
      url = "github:lukasl-dev/pi.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-flatpak = {
      url = "github:gmodena/nix-flatpak/?ref=v0.7.0";
    };

    niri = {
      url = "github:sodiboo/niri-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nsticky = {
      url = "github:lonerOrz/nsticky";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nfsm-flake = {
      url = "github:gvolpe/nfsm";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    helium = {
      url = "github:schembriaiden/helium-browser-nix-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Linear CLI (unofficial, Rust — schpet/linear-cli). Tracks main on
    # purpose: it's a fast-moving tool and the flake's only consumer is the
    # `linear` binary. Not in nixpkgs. Bump: nix flake lock --update-input linear-cli
    linear-cli.url = "github:schpet/linear-cli";
  };

  outputs =
    inputs:
    inputs.flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
        "x86_64-darwin"
      ];

      imports = [
        inputs.flake-parts.flakeModules.modules
        inputs.home-manager.flakeModules.home-manager
        (inputs.import-tree ./modules)
      ];

      # Expose the evaluated flake-parts option tree at `flake.debug.options`.
      # Used by nixd (see .zed/settings.json) for option completion in module files.
      debug = true;
    };
}
