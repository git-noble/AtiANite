## Summary

<!-- Briefly describe what this PR adds, fixes, or removes -->

## Related Issue

<!-- Fixes # -->

## Verification Checklist

- [ ] `cd NiniteMacApp && swift test` passes locally
- [ ] `python3 scripts/verify-catalog.py --online` passes (if `shared/catalog.json` changed)
- [ ] `shared/catalog.json`, `web/catalog.json`, and `NiniteMacApp/Sources/NiniteMacCore/Resources/catalog.json` are in sync
- [ ] `node --check web/app.js` passes (if Web Picker changed)
- [ ] `./scripts/build-app.sh` builds and signs cleanly on Apple Silicon

## Security & SDLC Checklist

- [ ] No plaintext `http://` download URLs, third-party mirrors, or telemetry introduced
- [ ] All external inputs / cask tokens are strictly validated and shell arguments safely quoted
- [ ] No new admin / privilege prompts or Gatekeeper bypasses added without verification
- [ ] Relevant documentation (`README.md` / `SECURITY.md`) updated if behavior changed
