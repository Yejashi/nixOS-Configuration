# ChatGPT desktop (the Codex app): OpenAI's official Linux build (preview),
# not in nixpkgs. OpenAI folded the Codex desktop app into this one package.
# Repackages the .deb from OpenAI's apt repository unchanged and runs it in an
# FHS sandbox. It bundles native helpers of its own (codex, rg, tectonic, the
# code-mode host), which find a normal /usr/lib there without patchelf.
#
# Bump: copy Version and SHA256 from
#   curl -s https://persistent.oaistatic.com/codex-app-prod/linux/deb/dists/stable/main/binary-amd64/Packages
{
  lib,
  stdenvNoCC,
  fetchurl,
  dpkg,
  buildFHSEnv,
}:

let
  pname = "chatgpt";
  version = "26.1106.51428";

  unwrapped = stdenvNoCC.mkDerivation {
    pname = "${pname}-unwrapped";
    inherit version;

    src = fetchurl {
      url = "https://persistent.oaistatic.com/codex-app-prod/linux/deb/pool/main/c/chatgpt/chatgpt_${version}_amd64.deb";
      sha256 = "8356a7821930b135b741347faccbc43e1692b4424c3eab710a9af56c0bebb135";
    };

    nativeBuildInputs = [ dpkg ];
    # dpkg-deb -x fails on the setuid chrome-sandbox inside the build sandbox.
    unpackPhase = "dpkg-deb --fsys-tarfile $src | tar -x --no-same-permissions --no-same-owner";
    # Prebuilt Electron bundle: leave the binaries exactly as shipped.
    dontPatchELF = true;
    dontStrip = true;

    installPhase = ''
      runHook preInstall
      mkdir -p $out
      cp -a usr/lib usr/share $out/
      runHook postInstall
    '';
  };
in
buildFHSEnv {
  name = pname;
  inherit version;

  targetPkgs =
    pkgs: with pkgs; [
      # Electron/Chromium runtime (the .deb's Depends)
      alsa-lib
      at-spi2-atk
      at-spi2-core
      atk
      cairo
      cups
      dbus
      expat
      gdk-pixbuf
      glib
      glib.bin
      gtk3
      libdrm
      libgbm
      libGL
      libnotify
      libusb1
      libxkbcommon
      nspr
      nss
      openssl
      pango
      systemd
      tpm2-tss
      vulkan-loader
      libx11
      libxcb
      libxcomposite
      libxdamage
      libxext
      libxfixes
      libxrandr
      xdg-utils
      xz
      # Codex runs these in your projects (git is the .deb's Recommends)
      git
      openssh
    ];

  # codex-launcher is just `exec .../ChatGPT "$@"`.
  runScript = "${unwrapped}/lib/chatgpt/ChatGPT";

  extraInstallCommands = ''
    install -Dm644 ${unwrapped}/share/pixmaps/chatgpt.png \
      $out/share/pixmaps/chatgpt.png
    # The upstream entry also claims http/https; drop those so it can never
    # become the default browser.
    install -Dm644 ${unwrapped}/share/applications/chatgpt.desktop \
      $out/share/applications/chatgpt.desktop
    sed -i 's#x-scheme-handler/http;x-scheme-handler/https;##' \
      $out/share/applications/chatgpt.desktop
  '';

  passthru = { inherit unwrapped; };

  meta = {
    description = "OpenAI's official ChatGPT desktop app with Codex (Linux preview)";
    homepage = "https://developers.openai.com/codex/app";
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = pname;
  };
}
