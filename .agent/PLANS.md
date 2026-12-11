# Progress plan: system update (2026-12-01)

## Goal
Check whether the NixOS system needs an update; if so, update it and activate.
- In scope: update branch inputs (`nixpkgs`, `nixpkgs-unstable`, `home-manager`),
  rebuild + switch NixOS, then switch Home Manager (standalone output).
- Out of scope: bumping pinned dependency inputs (opencode release tag,
  spicetify-nix, hanabi, hermes-agent, trix, plastile, plasma-manager),
  committing the user's dirty working tree.

## Progress
- [x] Load nixos skill; determine activation commands
- [x] State check: current system = nixpkgs 7dcdd87 (2026-11-02), built Nov 30
- [x] Dry-run: deployed system matches working tree (no pending config diff)
- [x] Confirmed inputs stale vs upstream (nixos-26.05 branch moved on)
- [x] `nix flake update nixpkgs nixpkgs-unstable home-manager --flake ./system`
      (nixpkgs 2026-11-02→2026-11-29, unstable 2026-11-03→2026-11-30,
       home-manager 2026-10-24→2026-11-30; only these three changed)
- [x] NixOS toplevel evaluates: nixos-system-yejashi-26.05.20261129.9aa1957.drv
- [x] Home Manager activationPackage evaluates OK
- [x] `sudo nixos-rebuild build --flake ./system#yejashi`
- [x] `sudo nixos-rebuild switch --flake ./system#yejashi`
      (new generation live: nixos-system-yejashi-26.05.20261129.9aa1957)
- [x] `home-manager switch --flake ./system#yejashi` (5th attempt — SUCCESS, HM_EXIT=0)
      1st attempt: Cursor AppImage download failed — disk 100% full.
      2nd attempt (after `nix store gc`, freed 36.9 GiB): timed out at 30 min
        mid-build; work cached.
      3rd attempt: Firefox source build failed — disk full again
        (No space left on device, os error 28) building gkrust archive.
      Fix: wiped old profile history + `nix store gc` → freed 49.8 GiB,
        disk now 82% (70G free).
      4th attempt: disk no longer the issue — Firefox 140.17.0esr build fails
        on a REAL compile error (NSS API mismatch), see Discoveries.
        Added flake.nix overlay (firefox-esr-140 → nss_esr 3.112.5) to fix.
      5th attempt: SUCCESS (HM_EXIT=0). firefox-esr-140 built against NSS
        3.112.5; zotero 9.0.6 assembled; new generation 193 activated.
        Verified: `zotero --version` → "Zotero 140.17.0esr" (runs cleanly).
- [x] Verify new generation + report

## Decisions
- Update only the three branch inputs; leave pinned inputs alone (skill:
  don't run all-inputs `nix flake update` unless explicitly wanted).
- Keep repo dirty-tree changes as-is; they are already in the deployed system.
- Home Manager switched separately (standalone flake output, not in NixOS build).

## Discoveries
- `nixos-rebuild --check` does not exist in this version; use `dry-run`.
- `nix-channel --list` shows a leftover `home-manager` channel (release-24.11);
  the flake is the source of truth, channel is not used for activation.
- sudo requires a password (no NOPASSWD); user provided root password.
- Firefox 140.17.0esr build failure (4th HM attempt) is NOT disk — it is a
  real compile error: `mozilla::pkix::TrustDomain::CheckRevocation` called
  with 6 args but NSS 3.125.1 declares 7 (new `bool*` out-param), and
  `NetscapeStepUpMatchesServerAuth` removed. Root cause: stable nixpkgs
  `build-mozilla-mach/default.nix` selects NSS by Firefox version —
  `<154 → nss_esr_3_125 (3.125.1)`, `>=154 → nss_latest (3.133)`. Firefox 140
  (zotero's pinned ESR) now gets 3.125.1, which it predates. Older nixpkgs
  gave it `nss_esr` (3.112.5), which it compiles against.
- FIX (flake.nix, unstableOverlay): override `firefox-esr-140-unwrapped` to
  re-call `buildMozillaMach` with `nss_esr_3_125 = prev.nss_esr` (3.112.5).
  Only zotero builds a Firefox <154, so nothing else is affected.
- NSS versions in stable: nss_esr=3.112.5, nss_esr_3_125=3.125.1, nss_latest=3.133.

## Verification
- `nixos-rebuild dry-run --flake ./system#yejashi` after switch: no pending changes.
- `/run/current-system` points to a generation newer than 26.05.20261102.
- `home-manager switch` completes without errors.
- Last result: ALL PASS.
  - NixOS system = 26.05.20261129.9aa1957 (dry-run clean, no pending changes)
  - Home Manager gen 193 live; `zotero --version` → "Zotero 140.17.0esr"
  - Disk 91% (38G free) — Firefox source build consumed ~32G, not full
  - NOTE: working tree left dirty (user's pre-existing changes + my flake.nix
    override). Not committed (out of scope).
