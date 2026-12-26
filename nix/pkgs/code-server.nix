# code-server from its own releases. The one in nixpkgs is older and not in the binary cache, so each host, also a Pi, would
# compile VS Code. The same version as in crates/twodb-worker/src/wire/install.rs of the twodb repo.
{
  lib,
  stdenv,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  libsecret,
  krb5,
}:
let
  version = "4.151.0";
  inherit (stdenvNoCC.hostPlatform) system isLinux;
  release =
    {
      x86_64-linux = {
        name = "linux-amd64";
        sha256 = "91df6a8166151ff511b353a9e6b55eb07ac510c72f22d1ec2b6283e97a3bdd1a";
      };
      aarch64-linux = {
        name = "linux-arm64";
        sha256 = "c63a93feaf4f902ca3af7a0ce784777d0a0abbcfcf29376a722406696b75b4ef";
      };
      aarch64-darwin = {
        name = "macos-arm64";
        sha256 = "8c52d4e66586bd2ba4c5d29ebd013d9a6a6f0e66f4d7ce65f56c9d09aa78cdc5";
      };
    }
    .${system} or (throw "code-server is not packaged for ${system}");
in
stdenvNoCC.mkDerivation {
  pname = "code-server";
  inherit version;

  src = fetchurl {
    url = "https://github.com/coder/code-server/releases/download/v${version}/code-server-${version}-${release.name}.tar.gz";
    inherit (release) sha256;
  };

  nativeBuildInputs = [ makeWrapper ] ++ lib.optional isLinux autoPatchelfHook;
  buildInputs = lib.optionals isLinux [
    stdenv.cc.cc.lib
    libsecret
    krb5
  ];
  autoPatchelfIgnoreMissingDeps = [
    # Builds for musl, which are never loaded here.
    "libc.musl-*"
    # Only for the sign-in window of the Microsoft extension, which a server cannot show anyway.
    "libX11.so.6"
    "libdbus-1.so.3"
    "libcurl.so.4"
    "libcrypto.so.3"
    "libwebkit2gtk-4.1.so.0"
    "libgtk-3.so.0"
    "libgdk-3.so.0"
    "libsoup-3.0.so.0"
  ];
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/libexec $out/bin
    cp -r . $out/libexec/code-server
    # Its own start script needs the programs of a usual system.
    makeWrapper $out/libexec/code-server/lib/node $out/bin/code-server --add-flags $out/libexec/code-server
    runHook postInstall
  '';
  doInstallCheck = true;
  installCheckPhase = ''
    HOME=$TMPDIR $out/bin/code-server --version | grep -F ${version}
  '';

  meta = {
    description = "VS Code in the browser";
    homepage = "https://github.com/coder/code-server";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "aarch64-darwin"
    ];
    mainProgram = "code-server";
  };
}
