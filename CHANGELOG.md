# Changelog

## 0.4.1 — 2026-12-02

- Added a subtle application version indicator in the sidebar.
- First production update delivered through Sparkle.
- No changes to existing Instagram integrations, AI configuration or user data storage.

## 0.4.0 — 2026-11-18

### Added
- GitHub Flavored Markdown **tables** in Assistant chat (native SwiftUI grid, horizontal scroll, selectable cells, safe http(s) links).
- Heading levels **H1–H6** in Markdown renderer.
- Animated **Donate / Support Development** control (amber shimmer + hover particles; Reduce Motion aware).
- Funding page link from `.github/FUNDING.yml`: `https://akruel1.github.io/Akruel1/donate/`.
- Honest analytics labels: `0` / `—` / `Недоступно` / `Не поддерживается` (no warning badges on confirmed zeros).
- Clear copy for Meta Insights subcode **2108006** (media posted before professional conversion).
- Universal 2 packaging scripts (`package_universal_app.sh`, `package_universal_dmg.sh`).

### Fixed
- Media Insights queries omit `period` / `metric_type` (Account Insights shapes no longer leak into Media Insights).
- Batch Insights fail-fast with compact coverage summaries instead of N duplicate Graph errors.

### Distribution
- Target artifact: `MAC-Instagram-AI-v0.4.0-universal.dmg` (arm64 + x86_64).
- Ad-hoc signed; **not** Developer ID signed / **not** notarized unless a signing identity is supplied separately.

## 0.3.1

- Instagram Intelligence agentic tools, Unified Login Graph field compatibility, chat Markdown/composer polish.

## 0.3.0

- Initial public DMG pair for Intel and Apple Silicon.
