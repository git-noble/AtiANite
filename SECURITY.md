# Security Policy — NiniteMac

Because NiniteMac downloads macOS software installers and moves applications into `/Applications` (or `~/Applications`), security and transparency are first-class design goals.

## Security Architecture

1. **Zero Third-Party Mirrors:** NiniteMac never re-hosts or repackages vendor installers. Every `.dmg`, `.zip`, `.tar.*`, and `.pkg` is downloaded directly over HTTPS from the official software vendor's server.
2. **Metadata Resolution Without Homebrew:** Live download URLs, versions, and SHA-256 checksums are resolved from Homebrew's public static JSON API (`https://formulae.brew.sh/api/cask/`), while your curated app catalog stays 100% local inside the app bundle.
3. **Cryptographic & Signature Verification:**
   - Every downloaded file with a published checksum is verified via **SHA-256** (`CryptoKit`) before extraction.
   - Extracted `.app` bundles are verified with macOS `codesign --verify` before installation.
   - Updates swap atomically with an automatic backup and rollback if copying fails.
4. **Least-Privilege Execution:**
   - `.dmg` and `.zip` apps install without root privileges.
   - On non-admin accounts where `/Applications` is not writable, NiniteMac automatically falls back to `~/Applications`.
   - Only `.pkg` installers require administrator privileges, and NiniteMac batches all `.pkg` installs into a single macOS Touch ID / password prompt via `/usr/sbin/installer`.
   - The optional **Fresh-Mac Tweaks** tab only modifies standard, user-scoped macOS `defaults` keys (each reversible with **Reset to Default**) or triggers Apple's built-in `/usr/sbin/softwareupdate` / `xcode-select` utilities when explicitly clicked by the user.
5. **Zero Telemetry:** NiniteMac collects no analytics, crash telemetry, usage tracking, or personal data. The only network requests it makes are:
   - `formulae.brew.sh/api/cask/*` (metadata resolution / 7,000+ app search)
   - Official vendor download servers (when installing/updating)
   - `api.github.com/repos/git-noble/NiniteMac/releases/latest` (only when you explicitly click **Check for NiniteMac Updates**)

## Auditing & Building From Source

You never have to trust a pre-built binary. You can inspect every line of Swift and JavaScript in this repository and build `NiniteMac.app` locally:

```zsh
./scripts/build-app.sh
```

## Reporting a Vulnerability

If you discover a security vulnerability in NiniteMac (such as a command-injection bug, path traversal, or checksum bypass):

1. **Do not** open a public issue with exploit details.
2. Report it privately using GitHub Security Advisories at:
   https://github.com/git-noble/NiniteMac/security/advisories/new
3. Or contact the maintainer (**Atilla Soylu**) via https://github.com/git-noble.

We will acknowledge reports promptly and publish a patched release with full credit if desired.
