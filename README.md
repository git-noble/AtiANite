# AtiaNite *(for Mac — by AtiA)*

**AtiaNite** is a free, native macOS bulk app installer and updater inspired by the legendary **Ninite** for Windows.

> **App Support Note:** **Apple Silicon (`arm64`) Only Right Now.** Intel (`x86_64`) Mac support is not yet included in pre-built releases.

---

## Story & Credit to Ninite

Over the years, I used **Ninite for Windows** countless times when setting up fresh machines—saving hundreds of hours of clicking through installers, declining bundled bloatware, and hunting down download links. Full credit goes to the team at **Secure by Design Inc.** for pioneering that effortless *"check the boxes, click once, walk away"* workflow.

Moving to macOS, I wanted that exact same zero-friction experience—native to Apple Silicon, requiring **no Homebrew or Terminal setup**, downloading directly from official vendor servers with SHA-256 and Apple code-signature verification. I built **AtiaNite** to give something back to the Mac community.

*Created by **Atilla Soylu (AtiA)** ([github.com/git-noble](https://github.com/git-noble)).*

*Disclaimer: AtiaNite is an independent open-source community project inspired by Ninite for Windows and is **not** affiliated with, sponsored by, or endorsed by Ninite or Secure by Design Inc.*

---

## Screenshots

### App Picker — Curated Grid, Presets & Real macOS Icons
![AtiaNite App Picker](./docs/screenshots/AtiaNite-1-App-Picker.png)

### Installed & Updates — Version Comparison, Vendor Links & Snapshot My Mac
![AtiaNite Installed and Updates](./docs/screenshots/AtiaNite-2-Installed-Updates.png)

### Machine Profiles & Starter Presets
![AtiaNite Machine Profiles](./docs/screenshots/AtiaNite-3-Machine-Profiles.png)

### Fresh-Mac Tweaks — Reversible Finder, Dock & Runtime Power Pack
![AtiaNite Fresh-Mac Tweaks](./docs/screenshots/AtiaNite-4-FreshMac-Tweaks.png)

---

## Features

- **Zero Prerequisites & Fully Independent:** Never requires Homebrew or Xcode Command Line Tools on your Mac. The curated **59-app** catalog is bundled directly inside `AtiaNite.app`, and live vendor URLs/checksums are resolved on demand from Homebrew's public static Cask JSON API (`formulae.brew.sh/api/cask`).
- **Curated 59-App Picker + Search 7,000+ Apps:** Clean Ninite-style 7-category checkbox grid, 4 starter presets, and a live searchable directory of 7,000+ macOS apps.
- **Silent Installs & Honest Post-Install Verification:**
  - Automatically detects `.dmg`, `.zip`, `.tar.*`, and `.pkg` installers via both HTTP `Content-Disposition` headers and binary magic bytes (so even extensionless vendor download URLs work seamlessly).
  - Silently mounts `.dmg` (including EULA-gated images), extracts `.zip` / `.tar.*`, verifies SHA-256 + `codesign`, and swaps `.app` bundles atomically with rollback on error.
  - Inspects the installed `.app` bundle after install (reporting actual version, size, and code-signing Team ID) and flags two-stage online stub launchers (like Discord) honestly when vendor first-run setup is still needed.
- **Single Admin Prompt & Non-Admin `~/Applications` Fallback:**
  - Automatically checks whether `/Applications` is writable; on standard/non-admin accounts, AtiaNite falls back cleanly to `~/Applications` with zero admin prompts.
  - When installing `.pkg` packages, AtiaNite verifies each package signature (`pkgutil --check-signature`), batches them behind **one** macOS Touch ID / administrator prompt, and captures real `/usr/sbin/installer -verboseR` logs.
- **Recovery, Clean Uninstall & Log File Inspector:**
  - Built-in **Quit & Clean Reinstall**, **Clean & Reinstall**, **Clean Uninstall** (cleans `~/Library` leftovers to Trash), and **Read Log Files** (reads AtiaNite install transcripts, vendor setup logs, and macOS crash reports).
- **Snapshot My Mac & Fresh-Mac Tweaks (Optional Power Pack):**
  - **Snapshot My Mac:** Export every adopted app on your current Mac as a `.atianite` file or 1-click `atianite://` clone link for setting up a new Mac in minutes.
  - **Fresh-Mac Tweaks:** Safe, reversible one-click toggles for Finder file extensions, Path Bar, Status Bar, hidden dotfiles, faster Dock auto-hide, skipping `.DS_Store` on network & USB drives, plus Rosetta 2 and Xcode Command Line Tools.
- **Native macOS Polish:** Shows real native macOS app icons from `/Applications`, current vs. new version badges, and quick links to each vendor's website & release notes.
- **Web Picker + Dual Handoff:**
  - **Returning Users:** `atianite://install?apps=...&autostart=1` deep links (with mandatory in-app confirmation dialog) & portable `.atianite` profile files.
  - **Brand-New Macs:** Single-click `Install-AtiaNite-Bundle.command` bootstrapper generated right in the browser.
- **Built-In Update Checker:** Check GitHub Releases directly from AtiaNite's toolbar, app menu, or menu bar icon to see when a newer version is available.

---

## Download & Installation (macOS — Apple Silicon Only)

1. Download the latest `AtiaNite-v*-arm64.dmg` (or `.zip`) from the **[Releases](https://github.com/git-noble/AtiaNite/releases)** page.
2. Drag **`AtiaNite.app`** into **`/Applications`** (or `~/Applications` on a standard user account).

### First Launch on Unsigned Open-Source Builds (macOS Gatekeeper)

Because AtiaNite is a free, community-built open-source app distributed without a paid Apple Developer notarization certificate, macOS Gatekeeper may display *"Apple could not verify AtiaNite"* on first launch.

You can approve it in either of two ways:

- **One-line Terminal command:**
  ```zsh
  xattr -cr /Applications/AtiaNite.app
  ```
- **Or via macOS System Settings:** Try opening `AtiaNite.app` once, then go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.

*(Prefer to audit and compile it yourself? See [Building From Source](#building-from-source) below.)*

---

## Web Picker

The static Web Picker lives in [`web/`](./web) and can be hosted via GitHub Pages or run locally:

```zsh
./scripts/serve-web.sh
# Open http://localhost:8787 in your browser
```

---

## Building From Source

Requires macOS 14+ (Apple Silicon `arm64`) with Swift 6 (Xcode or Xcode Command Line Tools).

```zsh
git clone https://github.com/git-noble/AtiaNite.git
cd AtiaNite

# Run unit & security tests (16 Swift tests)
cd AtiaNiteApp
swift test
cd ..

# Validate catalog.json (add --online to verify all 59 cask tokens live)
python3 scripts/verify-catalog.py --online

# Build and package dist/AtiaNite.app (with optional version stamp)
APP_VERSION=v1.0.0 ./scripts/build-app.sh
open dist/AtiaNite.app
```

---

## Project Layout

- `shared/catalog.json` — Single source of truth for the 59 curated apps, 7 categories, and 4 presets.
- `AtiaNiteApp/` — Native Swift 6 / SwiftUI app (`AtiaNiteCore`, `AtiaNite`, `AtiaNiteCoreTests`).
- `web/` — Zero-dependency static Web Picker (deploys to GitHub Pages automatically via CI).
- `assets/` — High-res `AppIcon.png` & multi-resolution macOS `AppIcon.icns`.
- `scripts/` — `build-app.sh`, `serve-web.sh`, `verify-catalog.py`, and `generate-icon.swift`.
- `.github/workflows/release.yml` — Automated CI tests, tagged `.dmg`/`.zip`/`SHA256SUMS.txt` releases with SLSA Build Provenance, and GitHub Pages deploys.
- `.github/workflows/codeql.yml` & `.github/dependabot.yml` — Automated CodeQL SAST (Swift & JavaScript) and weekly GitHub Actions security updates.

---

## Third-Party Vendor Licenses

AtiaNite does **not** redistribute, modify, or re-license any third-party applications. Every app is downloaded directly from its official vendor server and remains governed by that vendor's own license agreement and terms of use.

Please refer to each software vendor's official website for its specific license terms (in AtiaNite, you can right-click any app in the Picker and choose **Visit Official Vendor Website & License**).

---

## Security & Privacy

See [SECURITY.md](./SECURITY.md) for full details on strict HTTPS enforcement, SHA-256 + `codesign` + `pkgutil` verification, external deep-link confirmation, CodeQL SAST, SLSA Build Provenance, zero telemetry, and responsible vulnerability disclosure.

---

## License

AtiaNite is released under the **MIT License** — free for personal and community use. See [LICENSE](./LICENSE) for details.

Copyright © 2026 **Atilla Soylu — AtiA** ([https://github.com/git-noble](https://github.com/git-noble)).
