{ ... }: {
  # Android dev on divine: Android Studio (app menu), adb/fastboot, and an
  # SDK with platform 17 + API-17 x86 system images + emulator for AVDs, plus
  # the modern platforms/build-tools/NDK/cmake that Tauri 2 Android builds
  # (compileSdk 37, cargo-ndk cross-compilation) need. An API-35 x86_64
  # google_apis system image is included for a modern emulator AVD (see
  # `inkeep-avd-create`).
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

      # API-35 x86_64 image for a modern AVD. Composed separately: androidenv
      # keys system images off platformVersions x systemImageTypes x abiVersions,
      # so adding "x86_64" to the main composition would also pull the ~1.7 GB
      # google_apis/x86_64 images for 34, 36 and 37 that nobody needs. There is
      # no x86 (32-bit) image for API 35, hence a separate composition rather
      # than widening abiVersions. google_apis (not playstore): playstore images
      # can't be used headless without a Google account.
      api35Image = androidenv.composeAndroidPackages {
        platformVersions = [ "35" ];
        includeSystemImages = true;
        includeEmulator = false;
        includeCmake = false;
        abiVersions = [ "x86_64" ];
        systemImageTypes = [ "google_apis" ];
      };
      api35SystemImage = "${api35Image.androidsdk}/libexec/android-sdk/system-images/android-35";

      # Link android-35 into the main SDK's own system-images/ tree. This must
      # happen inside the SDK derivation: androidenv wraps avdmanager/sdkmanager
      # with `--prefix ANDROID_HOME : <store SDK>`, which overrides whatever the
      # session says, so a separate overlay path would never be seen by
      # `avdmanager create avd -k system-images;android-35;...`.
      androidsdk = composed.androidsdk.overrideAttrs (
        finalAttrs: previousAttrs: {
          postInstall = (previousAttrs.postInstall or "") + ''
            ln -s ${api35SystemImage} $out/libexec/android-sdk/system-images/android-35
          '';
        }
      );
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

      # AVDs are deliberately NOT managed declaratively: avdmanager writes
      # absolute paths into ~/.android/avd/<name>.avd/config.ini plus a
      # <name>.ini pointer, which doesn't survive store-path changes. Run this
      # once after switching (idempotent thanks to --force):
      #
      #   inkeep-avd-create            # creates `api35` (Pixel 6, API 35 x86_64)
      #   emulator -avd api35          # add -no-window for headless
      #
      # `echo no` answers the "Do you wish to create a custom hardware profile"
      # prompt so the command works non-interactively.
      avdName = "api35";
      avdPackage = "system-images;android-35;google_apis;x86_64";
      avdCreate = pkgs.writeShellScriptBin "inkeep-avd-create" ''
        set -euo pipefail
        : "''${ANDROID_HOME:?ANDROID_HOME is not set; log out/in after switching}"
        image="$ANDROID_HOME/${lib.replaceStrings [ ";" ] [ "/" ] avdPackage}"
        if [ ! -f "$image/system.img" ]; then
          echo "error: $image/system.img not found" >&2
          exit 1
        fi
        # Quote the package id: its ";" separators are command separators in bash.
        echo no | avdmanager create avd \
          --name ${avdName} \
          --package "${avdPackage}" \
          --abi x86_64 \
          --device pixel_6 \
          --force
        echo "Created AVD '${avdName}'. Start it with: emulator -avd ${avdName}"
      '';
    in
    {
      environment.systemPackages = [
        pkgs.android-studio
        pkgs.android-tools
        androidCli
        avdCreate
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
