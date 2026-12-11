# Claude Desktop: Anthropic's official Linux build (beta), not in nixpkgs.
# Repackages the .deb from Anthropic's apt repository unchanged and runs it in
# an FHS sandbox, the same way it runs on Debian/Ubuntu. The app later
# downloads its own prebuilt binaries (the Claude Code runtime, MCP extensions),
# and those find a normal /usr/lib in the sandbox, so no patchelf is needed.
#
# Bump: pick the highest Version from
#   curl -s https://downloads.claude.ai/claude-desktop/apt/stable/dists/stable/main/binary-amd64/Packages
# (sort -V, the index is not ordered) and copy its Version and SHA256 below.
{
  lib,
  stdenvNoCC,
  fetchurl,
  dpkg,
  buildFHSEnv,
  runCommand,
  OVMF,
}:

let
  pname = "claude-desktop";
  version = "5.1231.2";

  unwrapped = stdenvNoCC.mkDerivation {
    pname = "${pname}-unwrapped";
    inherit version;

    src = fetchurl {
      url = "https://downloads.claude.ai/claude-desktop/apt/stable/pool/main/c/claude-desktop/claude-desktop_${version}_amd64.deb";
      sha256 = "eb4d16c9aff0a696366d88728f74fa55136be7cfde3c1fe35af4062b45955b6f";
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

  # Cowork runs a local VM and probes for Debian's firmware path. nixpkgs
  # ships the image under FV/, so give it the path it looks for.
  ovmfDebianLayout = runCommand "ovmf-debian-layout" { } ''
    mkdir -p $out/share/OVMF
    ln -s ${OVMF.fd}/FV/OVMF_CODE.fd $out/share/OVMF/OVMF_CODE.fd
  '';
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
      gtk3
      libdrm
      libgbm
      libGL
      libnotify
      libsecret
      libuuid
      libxkbcommon
      nspr
      nss
      pango
      systemd
      vulkan-loader
      libx11
      libxcb
      libxcomposite
      libxdamage
      libxext
      libxfixes
      libxrandr
      libxshmfence
      libxtst
      # Tray icon, opening links/files, trash
      libayatana-appindicator
      xdg-utils
      glib.bin
      # Cowork's local VM (the .deb's Recommends); virtiofsd is bundled
      qemu_kvm
      ovmfDebianLayout
      # Claude Code sessions shell out to these
      git
      openssh
    ];

  runScript = "${unwrapped}/lib/claude-desktop/claude-desktop";

  extraInstallCommands = ''
    mkdir -p $out/share
    cp -r ${unwrapped}/share/icons $out/share/
    install -Dm644 ${unwrapped}/share/applications/com.anthropic.Claude.desktop \
      $out/share/applications/com.anthropic.Claude.desktop
    # .mcpb / .dxt / .skill types, which postinst would register.
    install -Dm644 ${unwrapped}/lib/claude-desktop/resources/linux-mime/com.anthropic.Claude.xml \
      $out/share/mime/packages/com.anthropic.Claude.xml
  '';

  passthru = { inherit unwrapped; };

  meta = {
    description = "Anthropic's official Claude desktop app (Linux beta)";
    homepage = "https://claude.ai/download";
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = pname;
  };
}
