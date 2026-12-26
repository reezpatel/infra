# The worker of Decode (TwoDB v4), prebuilt by the release workflow of the twodb repo, so that no host compiles Rust.
# Update: `just update-twodb-worker 2.0.25`.
{
  lib,
  stdenv,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
}:
let
  release = lib.importJSON ./twodb-worker.json;
  inherit (stdenvNoCC.hostPlatform) system isLinux;
in
stdenvNoCC.mkDerivation {
  pname = "twodb-worker";
  inherit (release) version;

  src = fetchurl {
    url = "https://github.com/reezpatel/twodb/releases/download/v${release.version}/twodb-worker-${release.version}-${system}.tar.gz";
    hash = release.hashes.${system} or (throw "twodb-worker is not built for ${system}");
  };
  sourceRoot = ".";

  nativeBuildInputs = lib.optional isLinux autoPatchelfHook;
  buildInputs = lib.optional isLinux stdenv.cc.cc.lib;
  # On a Mac it would break the signature.
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    # The worker looks for the other two next to itself.
    install -Dm755 -t $out/bin twodb-worker twodb-holder decode-acp
    runHook postInstall
  '';
  doInstallCheck = true;
  installCheckPhase = ''
    for p in twodb-worker twodb-holder decode-acp; do $out/bin/$p --version; done
  '';

  meta = {
    description = "Runs the coding agents of a machine for the apps of Decode";
    homepage = "https://github.com/reezpatel/twodb";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = lib.attrNames release.hashes;
    mainProgram = "twodb-worker";
  };
}
