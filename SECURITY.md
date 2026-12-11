# Security Policy — AtiaNite (by AtiA)

Because **AtiaNite** downloads macOS software installers and moves applications into `/Applications` (or `~/Applications`), security and supply-chain transparency are built into every layer.

## Security Architecture

1. **Strict HTTPS Only (No Plaintext Downgrades):** Every vendor download URL and final redirected destination must use `https://` (TLS 1.2+). Plaintext `http://` or non-HTTPS redirects are blocked automatically in both the native app and the Web Picker bootstrapper.
2. **Zero Third-Party Mirrors:** AtiaNite never re-hosts or repackages vendor installers. Every `.dmg`, `.zip`, `.tar.*`, and `.pkg` is downloaded directly from the official software vendor's server.
3. **Cryptographic & Signature Verification:**
   - Every downloaded file with a published checksum is verified via **SHA-256** (`CryptoKit`) before extraction.
   - Extracted `.app` bundles are verified with macOS `codesign --verify` before installation, and `com.apple.quarantine` is only cleared when a verified Apple Developer `TeamIdentifier` is present (leaving macOS Gatekeeper intact for unsigned/ad-hoc community binaries).
   - Every `.pkg` installer is verified with `/usr/sbin/pkgutil --check-signature` to ensure a trusted Apple Developer Installer certificate **before** ever requesting root privileges.
   - Updates swap atomically with automatic backup and rollback if copying fails.
4. **External Deep-Link Protection (`atianite://`):**
   - AtiaNite never auto-executes installations directly from an external `atianite://` (or legacy `ninitemac://`) URL without explicit approval.
   - Incoming install links always open a confirmation dialog listing every requested app, highlighting any non-curated community casks, and requiring the user to click **Confirm & Install**.
   - All incoming app tokens are strictly validated against `^[a-z0-9@._+-]+$`.
5. **Least-Privilege Execution:**
   - `.dmg` and `.zip` apps install without root privileges.
   - On non-admin accounts where `/Applications` is not writable, AtiaNite automatically falls back to `~/Applications`.
   - Only signed `.pkg` installers require administrator privileges, batched into a single macOS Touch ID / password prompt with properly shell-quoted arguments.
   - The optional **Fresh-Mac Tweaks** tab only modifies standard, user-scoped macOS `defaults` keys (each reversible with **Reset to Default**) or triggers Apple's built-in `/usr/sbin/softwareupdate` / `xcode-select` utilities when explicitly clicked by the user.
6. **Zero Telemetry:** AtiaNite collects no analytics, crash telemetry, usage tracking, or personal data. The only network requests it makes are:
   - `formulae.brew.sh/api/cask/*` (metadata resolution / 7,000+ app search)
   - Official vendor download servers (when installing/updating)
   - `api.github.com/repos/git-noble/AtiaNite/releases/latest` (only when you explicitly click **Check for AtiaNite Updates**)
7. **Automated SDLC & Supply-Chain Controls:**
   - **CodeQL SAST** scans Swift and JavaScript on every push, pull request, and weekly schedule (`.github/workflows/codeql.yml`).
   - **Least-Privilege CI** enforces read-only permissions for all test/PR workflows and isolates release publishing to tagged builds.
   - **SLSA Build Provenance** attestations are generated for every release `.dmg` and `.zip` so users can verify artifacts cryptographically (`gh attestation verify`).
   - **Dependabot** monitors GitHub Actions dependencies weekly.

## Auditing & Building From Source

You never have to trust a pre-built binary. You can inspect every line of Swift and JavaScript in this repository and build `AtiaNite.app` locally:

```zsh
./scripts/build-app.sh
```

## Reporting a Vulnerability

If you discover a security vulnerability in AtiaNite (such as command injection, path traversal, or signature/checksum bypass):

1. **Do not** open a public issue with exploit details.
2. Report it privately using GitHub Security Advisories at:
   https://github.com/git-noble/AtiaNite/security/advisories/new
3. Or contact the maintainer (**Atilla Soylu — AtiA**) via https://github.com/git-noble.

We will acknowledge reports promptly and publish a patched release with full credit if desired.
