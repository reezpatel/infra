{inputs, ...}: let
  commonPackagesModule = {pkgs, ...}: {
    environment.systemPackages = with pkgs; [
      age
      bat
      curl
      eza
      fd
      fzf
      jq
      ripgrep
      tree
      vim
      wget
      autoenv
      # nix-update from its own flake (see inputs.nix-update): nixpkgs' 1.16.0
      # is broken with Nix 2.35 lazy flakes — `nix flake metadata` no longer
      # copies the flake source to the store, so nix-update's eval of
      # `--flake` packages fails. v1.17.0 prefetches instead.
      inputs.nix-update.packages.${pkgs.stdenv.hostPlatform.system}.default
      nh
      just
      nushell
      nerd-fonts.jetbrains-mono
      nh
      comma
      # moon (moonrepo task runner) from its own flake — see inputs.moon.
      inputs.moon.packages.${pkgs.stdenv.hostPlatform.system}.default
    ];

    # moon's binary cache (its flake's nixConfig is NOT honored for a
    # dependent flake, so without this every host compiles moon from Rust
    # source — painful on the Pis).
    nix.settings = {
      extra-substituters = ["https://moonrepo.cachix.org"];
      extra-trusted-public-keys = [
        "moonrepo.cachix.org-1:n4zm4mkV1Eoqck4mQvAhJM28EQwFLU7kW4dEbtAXbD8="
      ];
    };
  };
in {
  flake.modules.darwin.common-packages = commonPackagesModule;
  flake.modules.nixos.common-packages = commonPackagesModule;

  # `nix run .#nix-update` — same pinned version as environment.systemPackages
  # (see inputs.nix-update), so `just update-packages` works on any checkout
  # regardless of which nix-update the host's current system generation has.
  perSystem = {
    pkgs,
    ...
  }: {
    apps.nix-update = {
      type = "app";
      program = "${inputs.nix-update.packages.${pkgs.stdenv.hostPlatform.system}.default}/bin/nix-update";
    };
  };
}
