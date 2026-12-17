{inputs, ...}: {
  # Feature: runtimes (homeManager) — language runtimes and toolchains.
  #
  # Moved out of the system-wide advanced-packages set into the user's home
  # profile: only the primary user develops; system services bring their own
  # dependencies. Stays out of the editor modules on purpose — runtimes are
  # useful without an editor (scripts, CI, one-off commands).
  flake.modules.homeManager.runtimes = {pkgs, ...}: let
    # Android std targets for Tauri/cargo-ndk cross-compilation (divine).
    # nixpkgs' `rustc` only ships std for its host target (plus wasm/eBPF),
    # so `cargo build --target aarch64-linux-android` fails with
    # "can't find crate for `std`". rust-overlay's `rust-bin` instead joins
    # the prebuilt upstream toolchain with the extra `rust-std-*` components;
    # the host target is always included (the override list is additive).
    androidTargets = [
      "aarch64-linux-android"
      "armv7-linux-androideabi"
      "i686-linux-android"
      "x86_64-linux-android"
    ];
    rustPkgs = pkgs.extend inputs.rust-overlay.overlays.default;
    rustToolchain = rustPkgs.rust-bin.stable.latest.minimal.override {
      targets =
        if pkgs.stdenv.hostPlatform.isLinux
        then androidTargets
        else [];
    };
  in {
    home.packages = with pkgs; [
      go
      gcc
      nodejs_22
      yarn
      pnpm
      python3
      uv

      openjdk

      # rustc + cargo with the Android std libs baked in (one derivation).
      rustToolchain
      cargo-ndk # `cargo ndk` — Tauri's Android build driver
      # Editor LSP; nixpkgs' wrapper bakes in RUST_SRC_PATH for goto-def in std.
      rust-analyzer
    ];

    # environment.systemPackages = with pkgs; [
      # igraph
      # clang-tools
      # arduino-cli
      # docker-compose
    # ];
  };
}

