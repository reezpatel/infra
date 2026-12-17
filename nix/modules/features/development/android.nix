{ ... }: {
  # Android dev on divine: Android Studio (app menu), adb/fastboot, and an
  # SDK with platform 17 + API-17 x86 system images + emulator for AVDs.
  flake.modules.nixos.android =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      androidenv = pkgs.androidenv.override { licenseAccepted = true; };
      androidsdk =
        (androidenv.composeAndroidPackages {
          platformVersions = [ "17" ];
          includeSystemImages = true;
          includeEmulator = true;
          abiVersions = [ "x86" ];
          systemImageTypes = [ "google_apis" ];
        }).androidsdk;
      sdkRoot = "${androidsdk}/libexec/android-sdk";

      # Only tools without a system equivalent go on PATH. adb/fastboot come
      # from android-tools, and the SDK's mke2fs/make_f2fs must not shadow
      # e2fsprogs/s2fs-tools.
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
      ];

      # Set via PAM so app-menu launches (Studio) and terminals both see them.
      environment.sessionVariables = {
        ANDROID_HOME = sdkRoot;
        ANDROID_SDK_ROOT = sdkRoot;
      };

      users.users.${config.username}.extraGroups = [ "kvm" ];
    };
}
