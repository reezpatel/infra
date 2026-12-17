{ ... }: {
  # Android dev on divine: Android Studio (app menu), adb/fastboot, and an
  # SDK with platform 17 + API-17 x86 system images + emulator for AVDs, plus
  # the modern platforms/build-tools/NDK/cmake that Tauri 2 Android builds
  # (compileSdk 37, cargo-ndk cross-compilation) need.
  flake.modules.nixos.android =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      androidenv = pkgs.androidenv.override { licenseAccepted = true; };
      # Explicit platform versions (not numLatestPlatformVersions) so the SDK
      # is reproducible across nixpkgs bumps. 17 is for the existing api17 AVD;
      # 34-37 are what Tauri's Android template compiles against.
      composed = androidenv.composeAndroidPackages {
        platformVersions = [
          "17"
          "34"
          "35"
          "36"
          "37"
        ];
        includeSystemImages = true;
        includeEmulator = true;
        abiVersions = [ "x86" ];
        systemImageTypes = [ "google_apis" ];
        # NDK must live inside the composed SDK: Gradle/AGP would otherwise try
        # to auto-download it into the read-only nix-store ANDROID_HOME.
        includeNDK = true;
        ndkVersions = [ "latest" ];
        # buildToolsVersions/cmakeVersions default to "latest" (37.0.0 / 4.1.2
        # with the current nixpkgs repo.json); includeCmake defaults to true on x86_64.
      };
      androidsdk = composed.androidsdk;
      sdkRoot = "${androidsdk}/libexec/android-sdk";
      # Same string composeAndroidPackages uses for the $SDK/ndk/<version> symlink.
      ndkVersion = composed.ndk-bundle.version;
      ndkRoot = "${sdkRoot}/ndk/${ndkVersion}";

      # Only tools without a system equivalent go on PATH. adb/fastboot come
      # from android-tools, and the SDK's mke2fs/make_f2fs must not shadow
      # e2fsprogs/s2fs-tools. The NDK's clang/lld stay off PATH too — Tauri
      # locates them via the NDK linker env.
      pathBins = [
        "emulator"
        "mksdcard"
        "android"
        "apkanalyzer"
        "avdmanager"
        "d8"
        "lint"
        "profgen"
        "r8"
        "resourceshrinker"
        "retrace"
        "screenshot2"
        "sdkmanager"
      ];
      androidCli = pkgs.linkFarm "android-cli" (
        map (bin: {
          name = "bin/${bin}";
          path = "${androidsdk}/bin/${bin}";
        }) pathBins
      );
    in
    {
      environment.systemPackages = [
        pkgs.android-studio
        pkgs.android-tools
        androidCli
        # cc-crate builds in cargo-ndk/tauri shell out to cmake + ninja.
        # ninja is already provided by nvidia.nix on this host; cmake isn't.
        pkgs.cmake
      ];

      # Set via PAM so app-menu launches (Studio) and terminals both see them.
      environment.sessionVariables = {
        ANDROID_HOME = sdkRoot;
        ANDROID_SDK_ROOT = sdkRoot;
        # Gradle honours ANDROID_NDK_HOME/NDK_HOME so AGP never tries to
        # download the NDK; ANDROID_NDK_ROOT is read by various Rust tooling.
        ANDROID_NDK_HOME = ndkRoot;
        NDK_HOME = ndkRoot;
        ANDROID_NDK_ROOT = ndkRoot;
      };

      users.users.${config.username}.extraGroups = [ "kvm" ];
    };
}
