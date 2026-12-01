<p align="center">
  <img src="Resources/AppIcon/app-icon-256.png" width="128" height="128" alt="Instagram AI Studio icon">
</p>

<h1 align="center">Instagram AI Studio</h1>

<p align="center">
  <strong>A native macOS studio for local Instagram creative work</strong><br>
  Graphite interface · muted amber accents · Keychain-backed credentials · on-device first
</p>

<p align="center">
  macOS&nbsp;14+ · Intel&nbsp;x86_64 · Apple&nbsp;Silicon&nbsp;arm64
</p>

<p align="center">
  <strong>v0.4.1 Universal 2 DMG</strong> (Intel + Apple Silicon)<br>
  <code>MAC-Instagram-AI-v0.4.1-universal.dmg</code>
</p>

<p align="center">
  <sub>Production release artifacts and checksums are published through GitHub Releases.</sub>
</p>

---

## What it is

Instagram AI Studio is a **native SwiftUI** macOS application for managing local creative workflows around Instagram content. It emphasizes honest empty states, local persistence, and optional connections — never fabricated AI replies or forced cloud accounts.

## Capabilities

| Area | Status |
|------|--------|
| Overview & setup guidance | Available |
| Assistant (Claude, when configured) | Available — no fabricated replies if Claude is missing |
| Analytics (observed Instagram metrics) | Available when Instagram is connected |
| Integrations & dependency diagnostics | Available |
| Settings, Keychain credentials, local preferences | Available |
| Optional donations (crypto addresses + local QR) | Available |
| **Studio video editor** | **Coming soon** — intentionally gated in this release |

## Installation

1. Open `MAC-Instagram-AI-v0.4.1-universal.dmg` (Universal 2 — works on Intel and Apple Silicon).
2. Drag **Instagram AI Studio** into **Applications**.
3. Launch from Applications (see Gatekeeper notes below).

### Requirements

| Item | Value |
|------|--------|
| macOS | 14.0+ |
| Architecture | Universal 2 (`x86_64` + `arm64`) |
| Local Cloudflare / Wrangler / Node | **Not required** |
| Cloud Worker | `https://instagram-ai-studio-token-exchange.tecca5864.workers.dev` |

SHA-256: see `MAC-Instagram-AI-v0.4.1-universal.dmg.sha256`.

### Connect Instagram & Claude

1. **Instagram:** Settings → Connect (Unified Login). Browser completes OAuth via the public Worker HTTPS callback.
2. **Claude:** Settings → paste Anthropic API key (Keychain only). Prefer the Models API picker; no silent model switching.

### Meta Development Mode

Until App Review, only Meta App Roles / Test Users can connect. Add the customer as a role on the Meta app. Public access for arbitrary Instagram accounts is **not** confirmed without Advanced Access.

## Gatekeeper & signing

This release is **not signed with an Apple Developer ID** and has **not been notarized by Apple**. macOS may block the first launch. Use one of the methods below — do **not** disable Gatekeeper, run `spctl --master-disable`, or strip quarantine attributes.

### Method A — Control-click

1. Download the DMG for your Mac architecture.
2. Open the DMG and drag **Instagram AI Studio** into **Applications**.
3. In **Finder**, Control-click (right-click) the app and choose **Open**, if macOS offers this option.
4. Confirm **Open** when prompted.

### Method B — Privacy & Security

1. Attempt to open **Instagram AI Studio** from Applications.
2. If macOS blocks it, open **System Settings → Privacy & Security**.
3. Select **Open Anyway** when it appears for Instagram AI Studio.
4. Confirm the launch when asked.

When a Developer ID–signed and notarized build is published, this section will be updated.

## Feature availability & limitations

- **Studio** remains visible in the sidebar but is marked **Coming soon**. The editor UI is not offered in this release.
- **Claude** and **Instagram** connections are optional. Live Instagram OAuth uses the app’s shared Instagram App ID plus a server-side token exchange; end users do **not** create a Meta Developer app. Live flows are **not** claimed as verified without a real Instagram account test.
- No account registration is required for personalization; your display name stays on this Mac.
- Donations are optional. No payment processing, wallet connection, or seed-phrase requests.

## Connect Instagram

1. Open **Overview** or **Settings** and choose **Connect Instagram**.
2. Sign in on the official Instagram OAuth page in your browser.
3. Return to the app — the access token is stored in Keychain only.

Requires a deployed token-exchange Worker (`Services/InstagramTokenExchange`) and `INSTAGRAM_TOKEN_EXCHANGE_URL` (or a bundled production URL). Meta App Review / Live Mode is required before arbitrary public Instagram accounts can connect.

## Local dependencies

| Dependency | Required? | Notes |
|------------|-----------|-------|
| macOS 14+ | Yes | Intel or Apple Silicon |
| FFmpeg / FFprobe | Optional tooling | Detected from MacPorts (`/opt/local`), Homebrew Apple Silicon (`/opt/homebrew`), Homebrew Intel (`/usr/local`), or `PATH`. **Not bundled.** |
| Claude API key | Optional | Stored in Keychain when you add it |
| Instagram account | Optional | Connect via Instagram Login — no App Secret from the user |

Use **Integrations** inside the app for discovery and install guidance.

## Privacy

- Secrets use the macOS **Keychain** (`com.instagramaistudio` service namespace).
- Local state uses on-disk SQLite under Application Support.
- Display names and preferences are local only.
- Donation wallet addresses are immutable app configuration — never fetched remotely.
- Clipboard contents from “Copy address” are not logged.

## Develop / build from source

Requirements: Xcode 16+ (or matching Swift toolchain), macOS 14+.

```bash
git clone https://github.com/Akruel1/MAC-Instagram-AI.git
cd MAC-Instagram-AI

swift build
swift test
swift run TestHarness

# Generate .icns from Resources/AppIcon/AppIcon-master.png
Scripts/generate_app_icon.sh

# Architecture-specific app + DMG (local; does not publish)
Scripts/package_macos_app.sh release x86_64
Scripts/package_dmg.sh x86_64
Scripts/package_macos_app.sh release arm64
Scripts/package_dmg.sh arm64
```

Release automation: `.github/workflows/release.yml` (tag `v*`). Publishing still requires maintainer approval.

## Support the project

Optional crypto donations are available from the in-app **Donate** button. Networks and addresses are shown in the app with local QR codes — always verify the network before sending.

## License

No license file is published in this repository yet. All rights reserved until a license is added.
