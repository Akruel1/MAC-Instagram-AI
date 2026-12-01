# Phase 5.2.1 — Premium DMG Installer

Date: 2026-12-01

## Result

The v0.4.0 installer DMG now uses a branded Finder window matching Liquid Glass — Airy Indigo. The accepted application bundle was used as input and was not rebuilt, edited, installed, or launched. The final release-directory DMG is mounted read-only at `/Volumes/Instagram AI Studio`; its Finder window is open for manual inspection.

## Design and visual QA

- Native dark graphite canvas with restrained indigo/lavender illumination, glass-inspired icon plates, and a subdued amber glow that echoes the existing application icon.
- Finder supplies the original app icon, the real `/Applications` symlink icon, their labels, and native window controls. No app or folder icon is baked into the artwork.
- The artwork includes the product title, subtitle, drag instruction, version, Universal 2, and minimum macOS. Version and minimum OS are rendered from release metadata.
- Current host is macOS 15.7.9 in Dark appearance. The actual mounted Dark Finder window was reviewed. Light Finder runtime was not tested because changing the user's system appearance was out of scope; the neutral label strip `#767676` has calculated contrast of 4.62:1 against black and 4.54:1 against white.
- Initial Finder inspection revealed a clipped footer at an outer window height of 440pt. The script was refined to 680×466pt outer bounds, leaving 680×440pt for the artwork below the native title bar. The second actual mount confirms the full footer is visible.

Screenshot of the actual final release DMG Finder window:

`/tmp/MAC-Instagram-AI-phase51-v0.4.0/finder-dark-neutral.png`

The image is a window-only macOS screenshot, 1496×1068 pixels, not a mockup. The screenshot is not part of the release checksum manifest.

## Graphics and packaging

- Vector source: `Resources/Installer/background.svg`
- Retina raster: `Resources/Installer/background.png` — 1360×880 px, 144 dpi, sRGB.
- Deterministic native renderer: `Scripts/render_installer_background.swift`; CLI: `swift Scripts/render_installer_background.swift <output.png> <version> <min-macos>`.
- Universal DMG packager: `Scripts/package_universal_dmg.sh`.
- Per-architecture DMG packager: `Scripts/package_dmg.sh`.
- Volume name: `Instagram AI Studio`.
- Finder window outer bounds: 680×466pt; content/background: 680×440pt.
- Finder icon size: 96pt. App center: `{184, 207}`; Applications center: `{496, 207}`.
- Toolbar, sidebar, status bar, and path bar are hidden. Finder selection is cleared. Packaging fails explicitly if the source art, renderer, app bundle comparison, or Finder styling fails; it never falls back to a plain DMG.
- Native `hdiutil` creates a temporary writable image for Finder styling and then converts it to read-only compressed `UDZO`. No third-party dependency or installer helper was added. Existing output is backed up before replacement.
- Existing release workflow already invokes these packaging scripts; no workflow change was required. Future per-architecture and Universal 2 builds receive the branded layout.

## Accepted app bundle preservation

Source app: `/tmp/MAC-Instagram-AI-phase52-repro/InstagramAIStudio-0.4.0-macOS-universal.app`

Mounted app: `/Volumes/Instagram AI Studio/Instagram AI Studio.app`

The source and staged/mounted app matched by recursive file contents, modes, and symlinks. The executable SHA-256 is identical: `2de6d91dc02e8ccc6c48d432efee14fe2bbe7a64fa0816498415bc77a0797daa`. Info.plist values match: Bundle ID `com.instagramaistudio.app`, version `0.4.0`, build `8`, minimum macOS `14.0`, production Appcast URL and production public key. The key value was compared without printing it. `codesign --verify --deep --strict` passed on the source and mounted bundles.

All 8 Mach-O files found in the bundle verify as x86_64 + arm64, including Sparkle, Autoupdate, Updater, Downloader, and Installer helper binaries. No app bundle files, resources, signatures, settings, or executable bytes changed. No application install or launch was performed.

## Final release artifacts

- Production candidate app: `/tmp/MAC-Instagram-AI-phase52-repro/InstagramAIStudio-0.4.0-macOS-universal.app`
- Branded Universal 2 DMG: `/tmp/MAC-Instagram-AI-phase51-v0.4.0/MAC-Instagram-AI-v0.4.0-universal.dmg`
- DMG size: 11,348,416 bytes.
- DMG SHA-256: `afa2b984ae9ceb7d81559ade15fcf7e92122e4988c7f3781af12f7211e064a65`
- DMG checksum sidecar: `/tmp/MAC-Instagram-AI-phase51-v0.4.0/MAC-Instagram-AI-v0.4.0-universal.dmg.sha256`
- Updated release manifest: `/tmp/MAC-Instagram-AI-phase51-v0.4.0/SHA256SUMS.txt`
- Screenshot: `/tmp/MAC-Instagram-AI-phase51-v0.4.0/finder-dark-neutral.png`
- Previous standard DMG preserved outside the publication manifest: `/tmp/MAC-Instagram-AI-phase51-v0.4.0.previous/MAC-Instagram-AI-v0.4.0-universal.dmg` (with its original sidecar).

The final DMG passes `hdiutil verify` and is `UDZO` read-only compressed. Its mounted filesystem reports `read-only`. The Applications item is a symlink to `/Applications`. Finder shows only the app and Applications alias as visible items; `.background`, `.DS_Store`, and `.fseventsd` are hidden/system entries. No secrets, local configuration, databases, or temporary development files were found in the mounted bundle. No Gatekeeper or SIP setting was changed. The app remains ad-hoc signed and not notarized.

The Sparkle ZIP, Appcast, and signed release notes were left byte-for-byte unchanged. Their SHA-256 values remain respectively:

- ZIP: `e6d7f0f0da222152260864888090605fe73c6a3ae909a04fe091a95bcc52cec5`
- Appcast: `86409ed3741405d1bc797db659493b3a969fece5dc78d3b82500c1be65b04272`
- Signed release notes: `6d3027a4605cae2e0d0f89fc67fe8b0d055bb7b3ffffda3b4529690f2526b9d8`

All four entries in `SHA256SUMS.txt` validate. The DMG is not part of Sparkle's Appcast and its replacement required no re-signing of Sparkle artifacts.

## Git paths changed in this phase

- Modified: `Scripts/package_dmg.sh`
- Updated from the accumulated untracked release script: `Scripts/package_universal_dmg.sh`
- Added: `Resources/Installer/background.svg`
- Added: `Resources/Installer/background.png`
- Added: `Scripts/render_installer_background.swift`
- Added: `PHASE_5_2_1_PREMIUM_DMG_REPORT.md`

No application Swift source, version, release workflow, signing key, OAuth, Worker, user data, or Sparkle signed files were changed. No files were staged or committed.

## Future release command

After the versioned Universal 2 `.app` is built at the standard path, run:

```zsh
Scripts/package_universal_dmg.sh
```

The script sources `Scripts/version.env`, reads `LSMinimumSystemVersion` from the app Info.plist, renders the matching footer, and places the DMG under `build/release/`. It can also target an isolated app and output directory:

```zsh
IAS_APP_OUTPUT_DIR=/path/to/app-root \
IAS_RELEASE_OUTPUT_DIR=/path/to/release-output \
Scripts/package_universal_dmg.sh
```

## Final status

| Check | Status | Evidence |
|---|---|---|
| PREMIUM INSTALLER DESIGN | PASS | Actual Finder screenshot reviewed after one layout refinement. |
| RETINA BACKGROUND | PASS | Deterministic SVG source and 1360×880 PNG at 144 dpi. |
| BRAND CONSISTENCY | PASS | Airy Indigo palette and original application icon. |
| FINDER VISUAL QA | CONDITIONAL PASS | Actual Dark appearance verified; Light runtime not tested, but both system label colors meet 4.5:1 over the neutral strip. |
| DRAG AND DROP INSTALLATION | PASS | Standard Finder app item and native `/Applications` symlink; no privileged helper. No install was performed over the user's app. |
| APPLICATION BUNDLE INTEGRITY | PASS | Recursive contents/modes/symlinks match; executable hash and strict signature match. |
| UNIVERSAL 2 | PASS | All 8 bundle Mach-O components verify x86_64 and arm64. |
| CODE SIGNATURE VALIDATION | PASS | Strict deep verification passed; ad-hoc, not notarized. |
| DMG INTEGRITY | PASS | hdiutil verification, UDZO/read-only mount, alias target checked. |
| SPARKLE ARTIFACT PRESERVATION | PASS | ZIP, Appcast, and signed notes unchanged. |
| CHECKSUM VALIDATION | PASS | Updated DMG sidecar and all combined manifest entries pass. |
| SECRET SCANNING | PASS | No private keys, credentials, databases, or local configuration in the DMG. |
| FUTURE RELEASE AUTOMATION | PASS | Existing local and CI scripts use the branded packagers and release metadata. |
| ZERO BUDGET | PASS | Native macOS tools and Swift/AppKit only; no paid services or dependencies. |
| READY FOR MANUAL INSTALLER ACCEPTANCE | YES | Final release DMG is mounted and open in Finder for user review. |
