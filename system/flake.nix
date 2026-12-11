{
  description = "A simple NixOS flake";

  inputs = {
    # NixOS official package source, using the nixos-26.05 branch
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

    # Used only for a handful of fast-moving packages (see the overlay below),
    # so the rest of the system stays on the stable release.
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    # OpenCode 2 comes from upstream's own flake: nixpkgs only packages the 1.x
    # line. Pinned to a release tag rather than the dev branch, which moves
    # several times a day. Bump the tag to upgrade.
    opencode.url = "github:anomalyco/opencode/v2.2.5";

    # Hermes Agent (CLI + Electron desktop) from Nous Research's own flake;
    # not in nixpkgs. Pinned to a release tag, same reasoning as opencode.
    # Its nixpkgs is left alone: the package is built against the uv2nix lock
    # upstream tests with, and following ours would just invite breakage.
    hermes-agent.url = "github:NousResearch/hermes-agent/v0.22.6";

    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    spicetify-nix = {
      url = "github:yuu-fur/spicetify-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    zen-browser.url = "github:0xc000022070/zen-browser-flake";

    hanabi = {
      url = "github:jeffshee/gnome-ext-hanabi";
      flake = false;
    };

    # Declarative KDE Plasma settings (theme, panel, shortcuts) for home-manager.
    plasma-manager = {
      url = "github:nix-community/plasma-manager";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    # Plastile, the KWin tiling script. `nix flake update plastile` to bump.
    plastile = {
      url = "github:Yejashi/plastile";
      flake = false;
    };

    # triX host module: Hermes MCP servers + skills, the triX app, timers.
    # git+file copies only files git tracks: commit triX changes, then
    # `nix flake update trix`.
    trix.url = "git+file:///home/yejashi/Documents/repos/triX";

  };

  outputs = { self, nixpkgs, nixpkgs-unstable, opencode, home-manager, ... }@inputs:
    let
      system = "x86_64-linux";

      # Packages that move faster than the stable release can keep up with.
      unstableOverlay = final: prev:
        let
          unstable = import nixpkgs-unstable {
            inherit system;
            config = prev.config;
          };
          upstreamOpencode = opencode.packages.${system}.default;
          # OpenCode 2.2.5's published flake has a stale fixed-output hash for
          # its Bun dependency tree. Keep the upstream package and replace only
          # the hash Nix reports for this immutable release.
          opencodeNodeModules = upstreamOpencode.node_modules.override {
            hash = "sha256-+GgLX4lq8fPOJVoDGp220uiCTLB0ZwrBkcNo36q9MZU=";
          };
        in
        {
          # OpenCode 2 from upstream: see the opencode input above.
          opencode = upstreamOpencode.override {
            node_modules = opencodeNodeModules;
          };

          # Stable's llama-cpp is built CPU-only (GGML_VULKAN=FALSE) and is
          # ~1400 commits behind, missing flags this host's config relies on
          # (--spec-type draft-mtp, --fit, --load-mode). The RX 6750 XT has
          # no ROCm support in nixpkgs, so Vulkan is the only GPU backend.
          llama-cpp-vulkan = unstable.llama-cpp-vulkan;

          # Stable's T3 Code lags behind this fast-moving app;
          # its OpenCode provider is what reaches the tellico models.
          # Electron leaf, nothing links against it.
          t3code = unstable.t3code;

          # Panel Colorizer plasmoid (compiled plugin, loaded by plasmashell)
          # must match the unstable Plasma in plasmaOverlay. It lives here,
          # not there, because plasma-manager adds it to home.packages from
          # home-manager's pkgs whenever a panel uses the widget. It is a
          # leaf, so nothing stable links against its unstable libraries.
          plasma-panel-colorizer = unstable.plasma-panel-colorizer;

          # The 2026-10-07 nixpkgs bump moved this from 2025-02-10 to
          # 2026-07-07, and that release ships three symlinks pointing at icon
          # names the tarball no longer contains (xsi-addon-symbolic,
          # org.xfce.appfinder, and the -dark copy of the first). The
          # noBrokenSymlinks hook makes those a build failure, which breaks
          # both this package and anything pulling it in -- here, systemPackages
          # and gtk.iconTheme. The dangling entries are icons for apps this
          # host does not install, so GTK never looks them up; skipping the
          # check keeps the theme on the current release instead of pinning it
          # back. Drop this once upstream prunes the stale links.
          tela-circle-icon-theme = prev.tela-circle-icon-theme.overrideAttrs {
            dontCheckForBrokenSymlinks = true;
          };

          gnome-ext-hanabi = prev.callPackage ../users/yejashi/pkgs/hanabi.nix { src = inputs.hanabi; };

          # Zotero 9 pins firefox-esr-140 (Gecko 140). Stable's buildMozillaMach
          # selects nss_esr_3_125 (NSS 3.125.1) for any Firefox < 154, but Firefox
          # 140's source predates NSS 3.125's mozpkix API change (CheckRevocation
          # gained a parameter; NetscapeStepUpMatchesServerAuth was removed) and
          # fails to compile against it. Rebuild it against nss_esr (NSS 3.112.5),
          # the NSS Firefox 140 was built against before the 3.125 bump. Nothing
          # else in this config builds a Firefox < 154, so only zotero's
          # firefox-esr-140 is affected.
          firefox-esr-140-unwrapped = import (nixpkgs + "/pkgs/applications/networking/browsers/firefox/packages/firefox-esr-140.nix") {
            inherit (prev) stdenv lib callPackage fetchurl nixosTests;
            buildMozillaMach = opts: prev.callPackage (import (nixpkgs + "/pkgs/build-support/build-mozilla-mach/default.nix") opts) {
              nss_esr_3_125 = prev.nss_esr;
            };
          };
        };

      # Plasma 6.7 from unstable: stable ships KWin 6.6, and Plastile needs
      # KWin >= 6.7. Same Qt (6.11) on both branches. This moves the whole KDE
      # stack (frameworks, Plasma, KDE apps); GNOME is untouched.
      #
      # System only, not home-manager: unstable's KDE libraries need its newer
      # glibc, so any stable package built against them (LibreOffice's Qt
      # backend, for one) would be rebuilt from source and fail to link.
      plasmaOverlay = final: prev:
        let
          unstable = import nixpkgs-unstable {
            inherit system;
            config = prev.config;
          };
        in
        {
          # The 26.05 Plasma module still includes kwin-x11 in its optional
          # package list, but current Plasma removed that EOL package. Keep a
          # harmless placeholder until the stable module catches up; Plasma's
          # supported Wayland session comes from the rest of kdePackages.
          kdePackages = unstable.kdePackages // {
            kwin-x11 = prev.runCommand "kwin-x11-removed" { } ''
              mkdir -p "$out"
            '';
          };
          # Compiled KWin effect: must match the KWin above.
          kde-rounded-corners = unstable.kde-rounded-corners;
          # Window decoration + Qt style plugins loaded by KWin and Qt apps:
          # same reason.
          klassy = unstable.klassy;
          darkly = unstable.darkly;
          # Built with unstable's toolchain for the same glibc reason.
          plastile = unstable.callPackage ../users/yejashi/pkgs/plastile.nix { src = inputs.plastile; };
        };
    in
    {
      nixosConfigurations.yejashi = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = { inherit inputs; };
        modules = [
          ./configuration.nix
          { nixpkgs.overlays = [ unstableOverlay plasmaOverlay ]; }
        ];
      };

      homeConfigurations.yejashi = home-manager.lib.homeManagerConfiguration {
        pkgs = import nixpkgs {
          inherit system;
          overlays = [ unstableOverlay ];
        };
        extraSpecialArgs = { inherit inputs; };
        modules = [ ../users/yejashi/home.nix ];
      };

    };
}
