#!/usr/bin/env python3
"""
Validates shared/catalog.json schema, category/preset references, and (with --online)
checks every curated caskToken live against https://formulae.brew.sh/api/cask/<token>.json.
"""
import argparse
import concurrent.futures
import json
import pathlib
import sys
import urllib.error
import urllib.request


def check_cask_online(app: dict) -> tuple[str, bool, str]:
    token = app["caskToken"]
    url = f"https://formulae.brew.sh/api/cask/{token}.json"
    req = urllib.request.Request(url, headers={"User-Agent": "NiniteMac-CatalogCheck/1.0"})
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            data = json.loads(resp.read().decode("utf-8"))
            version = data.get("version", "latest")
            has_url = bool(data.get("url"))
            return (token, has_url, f"v{version}" if has_url else "missing url field")
    except urllib.error.HTTPError as exc:
        return (token, False, f"HTTP {exc.code}")
    except Exception as exc:
        return (token, False, str(exc))


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate NiniteMac shared/catalog.json")
    parser.add_argument("--online", action="store_true", help="Verify all cask tokens against formulae.brew.sh")
    args = parser.parse_args()

    root = pathlib.Path(__file__).resolve().parent.parent
    catalog_path = root / "shared" / "catalog.json"

    with catalog_path.open("r", encoding="utf-8") as f:
        catalog = json.load(f)

    categories = {c["id"] for c in catalog.get("categories", [])}
    apps = catalog.get("apps", [])
    presets = catalog.get("presets", [])

    errors: list[str] = []
    seen_ids: set[str] = set()
    for app in apps:
        app_id = app.get("id", "")
        if not app_id or app_id in seen_ids:
            errors.append(f"Duplicate or empty app id: {app_id!r}")
        seen_ids.add(app_id)
        if app.get("category") not in categories:
            errors.append(f"App '{app_id}' references unknown category '{app.get('category')}'")
        if not app.get("caskToken"):
            errors.append(f"App '{app_id}' is missing caskToken")

    for preset in presets:
        for pid in preset.get("appIds", []):
            if pid not in seen_ids:
                errors.append(f"Preset '{preset.get('id')}' references unknown app '{pid}'")

    if errors:
        print("❌ Offline catalog validation failed:", file=sys.stderr)
        for e in errors:
            print(f"  - {e}", file=sys.stderr)
        return 1

    print(f"✅ Offline catalog valid: {len(apps)} apps, {len(categories)} categories, {len(presets)} presets.")

    if args.online:
        print(f"🔎 Checking {len(apps)} cask tokens live against formulae.brew.sh...")
        failures: list[tuple[str, str]] = []
        with concurrent.futures.ThreadPoolExecutor(max_workers=10) as pool:
            for token, ok, detail in pool.map(check_cask_online, apps):
                if not ok:
                    failures.append((token, detail))
        if failures:
            print("❌ Dead or renamed cask tokens found:", file=sys.stderr)
            for token, detail in failures:
                print(f"  - {token}: {detail}", file=sys.stderr)
            return 1
        print(f"✅ All {len(apps)} cask tokens resolved cleanly!")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
