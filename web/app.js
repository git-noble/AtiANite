const state = {
  catalog: null,
  selectedIds: new Set(),
  customApps: new Map(), // token -> catalog-like app object
  filterQuery: "",
  communityIndex: null,
  communityLoading: false
};

const els = {
  filterInput: document.getElementById("filterInput"),
  presetsBar: document.getElementById("presetsBar"),
  pickerGrid: document.getElementById("pickerGrid"),
  selectedCount: document.getElementById("selectedCount"),
  selectionHint: document.getElementById("selectionHint"),
  clearBtn: document.getElementById("clearBtn"),
  downloadProfileBtn: document.getElementById("downloadProfileBtn"),
  openAppBtn: document.getElementById("openAppBtn"),
  downloadBootstrapBtn: document.getElementById("downloadBootstrapBtn"),
  toggleCommunityBtn: document.getElementById("toggleCommunityBtn"),
  communityDrawer: document.getElementById("communityDrawer"),
  closeCommunityBtn: document.getElementById("closeCommunityBtn"),
  communitySearchInput: document.getElementById("communitySearchInput"),
  communityStatus: document.getElementById("communityStatus"),
  communityResults: document.getElementById("communityResults"),
  handoffModal: document.getElementById("handoffModal"),
  closeModalBtn: document.getElementById("closeModalBtn"),
  doneModalBtn: document.getElementById("doneModalBtn"),
  reDownloadBootstrapBtn: document.getElementById("reDownloadBootstrapBtn"),
  modalSubtitle: document.getElementById("modalSubtitle"),
  terminalSnippet: document.getElementById("terminalSnippet"),
  deepLinkPreview: document.getElementById("deepLinkPreview"),
  copySnippetBtn: document.getElementById("copySnippetBtn"),
  copyDeepLinkBtn: document.getElementById("copyDeepLinkBtn")
};

async function init() {
  try {
    const res = await fetch("./catalog.json");
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    state.catalog = await res.json();
    renderPresets();
    renderGrid();
    updateActionBar();
  } catch (err) {
    els.pickerGrid.innerHTML = `<p style="color:#e74c3c;">Could not load catalog.json: ${escapeHTML(err.message)}. Start the local web server with <code>./scripts/serve-web.sh</code>.</p>`;
  }

  bindEvents();
}

function bindEvents() {
  els.filterInput.addEventListener("input", (e) => {
    state.filterQuery = e.target.value.trim().toLowerCase();
    renderGrid();
  });

  els.clearBtn.addEventListener("click", () => {
    state.selectedIds.clear();
    renderGrid();
    renderCommunityResults();
    updateActionBar();
  });

  els.downloadProfileBtn.addEventListener("click", downloadProfileFile);
  els.openAppBtn.addEventListener("click", openInNiniteMacApp);
  els.downloadBootstrapBtn.addEventListener("click", () => {
    downloadBootstrapScript();
    openHandoffModal();
  });
  els.reDownloadBootstrapBtn.addEventListener("click", downloadBootstrapScript);

  els.toggleCommunityBtn.addEventListener("click", async () => {
    els.communityDrawer.classList.toggle("hidden");
    if (!els.communityDrawer.classList.contains("hidden")) {
      els.communitySearchInput.focus();
      await loadCommunityIndex();
    }
  });

  els.closeCommunityBtn.addEventListener("click", () => {
    els.communityDrawer.classList.add("hidden");
  });

  els.communitySearchInput.addEventListener("input", renderCommunityResults);

  els.closeModalBtn.addEventListener("click", closeHandoffModal);
  els.doneModalBtn.addEventListener("click", closeHandoffModal);
  els.handoffModal.addEventListener("click", (e) => {
    if (e.target === els.handoffModal) closeHandoffModal();
  });

  els.copySnippetBtn.addEventListener("click", () => copyText(els.terminalSnippet.textContent, els.copySnippetBtn));
  els.copyDeepLinkBtn.addEventListener("click", () => copyText(els.deepLinkPreview.textContent, els.copyDeepLinkBtn));
}

function renderPresets() {
  const frag = document.createDocumentFragment();
  for (const preset of state.catalog.presets) {
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "preset-chip";
    btn.textContent = `${preset.name} (${preset.appIds.length})`;
    btn.title = preset.subtitle;
    btn.addEventListener("click", () => {
      state.selectedIds = new Set(preset.appIds);
      renderGrid();
      updateActionBar();
    });
    frag.appendChild(btn);
  }
  els.presetsBar.appendChild(frag);
}

function renderGrid() {
  if (!state.catalog) return;
  const q = state.filterQuery;
  els.pickerGrid.innerHTML = "";

  const categories = [...state.catalog.categories];
  const allApps = [...state.catalog.apps, ...state.customApps.values()];

  if (state.customApps.size > 0) {
    categories.push({
      id: "community",
      name: "Added from 7,000+ Directory",
      accentHex: "#FF9F0A"
    });
  }

  for (const category of categories) {
    const apps = allApps.filter((app) => {
      if (app.category !== category.id) return false;
      if (!q) return true;
      return (
        app.name.toLowerCase().includes(q) ||
        app.summary.toLowerCase().includes(q) ||
        app.caskToken.toLowerCase().includes(q)
      );
    });
    if (apps.length === 0) continue;

    const selectedInCat = apps.filter((a) => state.selectedIds.has(a.id)).length;
    const card = document.createElement("article");
    card.className = "category-card";

    card.innerHTML = `
      <div class="category-header">
        <div class="category-title">
          <span class="cat-dot" style="background:${escapeHTML(category.accentHex)}"></span>
          <span>${escapeHTML(category.name)}</span>
        </div>
        ${selectedInCat > 0 ? `<span class="cat-badge">${selectedInCat}</span>` : ""}
      </div>
      <div class="app-list"></div>
    `;

    const listEl = card.querySelector(".app-list");
    for (const app of apps) {
      const checked = state.selectedIds.has(app.id);
      const label = document.createElement("label");
      label.className = `app-row${checked ? " selected" : ""}`;
      label.innerHTML = `
        <input type="checkbox" ${checked ? "checked" : ""} />
        <div class="app-meta">
          <div class="app-name-line">
            <span class="app-name">${escapeHTML(app.name)}</span>
            ${app.requiresAdmin ? `<span class="pkg-tag" title="Batched into one single admin prompt">PKG</span>` : ""}
          </div>
          <div class="app-desc">${escapeHTML(app.summary)}</div>
        </div>
      `;
      label.querySelector("input").addEventListener("change", (e) => {
        if (e.target.checked) state.selectedIds.add(app.id);
        else state.selectedIds.delete(app.id);
        renderGrid();
        renderCommunityResults();
        updateActionBar();
      });
      listEl.appendChild(label);
    }

    els.pickerGrid.appendChild(card);
  }
}

function updateActionBar() {
  const count = state.selectedIds.size;
  const allAppsMap = new Map([...state.catalog.apps, ...state.customApps.values()].map((a) => [a.id, a]));
  const selectedApps = [...state.selectedIds].map((id) => allAppsMap.get(id)).filter(Boolean);
  const pkgCount = selectedApps.filter((a) => a.requiresAdmin).length;

  els.selectedCount.textContent = `${count} app${count === 1 ? "" : "s"} selected`;
  if (count === 0) {
    els.selectionHint.textContent = "Pick apps above or choose a quick preset to generate your installer.";
  } else if (pkgCount > 0) {
    els.selectionHint.textContent = `Includes ${pkgCount} .pkg installer${pkgCount === 1 ? "" : "s"} — batched under one single Touch ID / admin prompt.`;
  } else {
    els.selectionHint.textContent = "Zero admin prompts · Direct official vendor installs.";
  }

  const disabled = count === 0;
  els.clearBtn.disabled = disabled;
  els.downloadProfileBtn.disabled = disabled;
  els.openAppBtn.disabled = disabled;
  els.downloadBootstrapBtn.disabled = disabled;
}

// MARK: - 7,000+ Homebrew Cask Public JSON Search (No Homebrew Required)

async function loadCommunityIndex() {
  if (state.communityIndex || state.communityLoading) return;
  state.communityLoading = true;
  els.communityStatus.textContent = "Loading directory...";
  try {
    const res = await fetch("https://formulae.brew.sh/api/cask.json");
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    const raw = await res.json();
    state.communityIndex = raw.map((item) => ({
      token: item.token,
      name: (item.name && item.name[0]) || item.token,
      desc: item.desc || "",
      version: item.version || "latest"
    }));
    els.communityStatus.textContent = `${state.communityIndex.length.toLocaleString()} apps indexed`;
    renderCommunityResults();
  } catch (err) {
    els.communityStatus.textContent = `Offline or blocked: ${err.message}`;
  } finally {
    state.communityLoading = false;
  }
}

function renderCommunityResults() {
  if (!state.communityIndex) return;
  const q = els.communitySearchInput.value.trim().toLowerCase();
  const matches = q
    ? state.communityIndex
        .filter((x) => x.name.toLowerCase().includes(q) || x.token.toLowerCase().includes(q) || x.desc.toLowerCase().includes(q))
        .slice(0, 40)
    : state.communityIndex.slice(0, 24);

  els.communityResults.innerHTML = "";
  for (const item of matches) {
    const selected = state.selectedIds.has(item.token);
    const div = document.createElement("div");
    div.className = "community-item";
    div.innerHTML = `
      <div>
        <strong>${escapeHTML(item.name)}</strong>
        <small>${escapeHTML(item.token)} · v${escapeHTML(item.version)}</small>
        <small>${escapeHTML(item.desc.slice(0, 80))}</small>
      </div>
      <button class="btn btn-sm ${selected ? "btn-primary" : "btn-secondary"}" type="button">
        ${selected ? "Added ✓" : "+ Add"}
      </button>
    `;
    div.querySelector("button").addEventListener("click", () => {
      if (state.selectedIds.has(item.token)) {
        state.selectedIds.delete(item.token);
      } else {
        if (!state.catalog.apps.some((a) => a.id === item.token)) {
          state.customApps.set(item.token, {
            id: item.token,
            name: item.name,
            category: "community",
            summary: item.desc || "Community cask via official vendor URL",
            caskToken: item.token,
            requiresAdmin: false
          });
        }
        state.selectedIds.add(item.token);
      }
      renderGrid();
      renderCommunityResults();
      updateActionBar();
    });
    els.communityResults.appendChild(div);
  }
}

// MARK: - Dual Handoff: Deep Link, .ninitemac Profile, and Single-Click Fresh-Mac Bootstrap

const SAFE_TOKEN_RE = /^[a-z0-9@._+-]+$/;

function getSelectedTokens() {
  const allAppsMap = new Map([...state.catalog.apps, ...state.customApps.values()].map((a) => [a.id, a]));
  return [...state.selectedIds]
    .sort()
    .map((id) => ({ id, token: (allAppsMap.get(id)?.caskToken || id).toLowerCase() }))
    .filter((x) => SAFE_TOKEN_RE.test(x.token));
}

function buildDeepLink(autostart = true) {
  const ids = [...state.selectedIds].sort().join(",");
  return `atianite://install?apps=${encodeURIComponent(ids)}&autostart=${autostart ? "1" : "0"}`;
}

function openInNiniteMacApp() {
  const link = buildDeepLink(true);
  window.location.href = link;
}

function downloadProfileFile() {
  const profile = {
    id: crypto.randomUUID ? crypto.randomUUID() : `profile-${Date.now()}`,
    name: "AtiaNite Web Selection",
    description: `Generated from AtiaNite Web Picker (${state.selectedIds.size} apps)`,
    createdAt: new Date().toISOString(),
    appIds: [...state.selectedIds].sort()
  };
  triggerDownload(
    "my-mac-setup.atianite",
    JSON.stringify(profile, null, 2),
    "application/json"
  );
}

function buildBootstrapScript() {
  const items = getSelectedTokens();
  const deepLink = buildDeepLink(true);
  const tokensJSON = JSON.stringify(items.map((x) => x.token));

  return `#!/bin/zsh
# ==============================================================================
# AtiaNite (by AtiA) — Single-Click Fresh-Mac Bootstrapper
# Selected apps (${items.length}): ${items.map((x) => x.token).join(", ")}
# Zero Homebrew required — resolves official vendor URLs + SHA-256 directly.
# ==============================================================================
set -euo pipefail

DEEP_LINK="${deepLink}"

# 1. If AtiaNite.app is already installed, hand off straight to the native app!
if [[ -d "/Applications/AtiaNite.app" || -d "$HOME/Applications/AtiaNite.app" ]]; then
  echo "🚀 Opening AtiaNite.app with your ${items.length} selected apps..."
  open "$DEEP_LINK"
  exit 0
fi

echo "================================================================"
echo "  AtiaNite (by AtiA) — Unattended Fresh-Mac Installer (${items.length} apps)"
echo "  Direct official vendor downloads · Zero Homebrew required"
echo "================================================================"
echo ""

python3 - <<'PYEOF'
import hashlib, json, os, platform, plistlib, re, shlex, shutil, subprocess, sys, tempfile, urllib.request

TOKENS = [t for t in ${tokensJSON} if re.fullmatch(r"[a-z0-9@._+-]+", t)]
ARCH = "arm64" if platform.machine() == "arm64" else "x86_64"
ARM_VARS = ["arm64_tahoe", "arm64_sequoia", "arm64_sonoma", "arm64_ventura", "arm64_monterey"]
INTEL_VARS = ["tahoe", "sequoia", "sonoma", "ventura", "monterey"]
PENDING_PKGS = []
TMP_ROOT = tempfile.mkdtemp(prefix="atianite-bootstrap-")

def verify_pkg_signature(pkg_path):
    proc = subprocess.run(["/usr/sbin/pkgutil", "--check-signature", pkg_path], capture_output=True, text=True)
    if proc.returncode != 0 or "Status: signed" not in proc.stdout:
        raise RuntimeError(f"Blocked unsigned or invalid .pkg signature: {os.path.basename(pkg_path)}")

def has_developer_team_id(app_path):
    proc = subprocess.run(["/usr/bin/codesign", "-dv", app_path], capture_output=True, text=True)
    for line in proc.stderr.splitlines():
        if line.startswith("TeamIdentifier="):
            val = line.split("=", 1)[1].strip()
            return bool(val and val != "not set")
    return False

def fetch_cask(token):
    url = f"https://formulae.brew.sh/api/cask/{token}.json"
    req = urllib.request.Request(url, headers={"User-Agent": "AtiaNite-Bootstrap/1.0"})
    with urllib.request.urlopen(req, timeout=20) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    version = data.get("version", "latest")
    dl_url = data.get("url")
    sha = data.get("sha256")
    variations = data.get("variations") or {}
    for key in (ARM_VARS if ARCH == "arm64" else INTEL_VARS):
        if key in variations:
            ov = variations[key]
            version = ov.get("version", version)
            dl_url = ov.get("url", dl_url)
            sha = ov.get("sha256", sha)
            break
    return data.get("name", [token])[0], version, dl_url, None if sha in (None, "", "no_check") else sha.lower()

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest().lower()

def find_bundle(root, ext):
    for dirpath, dirnames, filenames in os.walk(root):
        for d in list(dirnames):
            if d.lower().endswith(f".{ext}"):
                return os.path.join(dirpath, d)
        for f in filenames:
            if f.lower().endswith(f".{ext}"):
                return os.path.join(dirpath, f)
    return None

def mount_dmg(dmg_path):
    proc = subprocess.run(
        ["/usr/bin/hdiutil", "attach", dmg_path, "-nobrowse", "-readonly", "-plist"],
        input=b"Y\\n", capture_output=True, check=True
    )
    xml_idx = proc.stdout.find(b"<?xml")
    plist = plistlib.loads(proc.stdout[xml_idx:])
    for ent in plist.get("system-entities", []):
        if "mount-point" in ent:
            return ent["mount-point"]
    raise RuntimeError("No mount-point found in DMG")

def detect_format(path):
    lower = path.lower()
    if lower.endswith(".pkg"): return "pkg"
    if lower.endswith(".dmg"): return "dmg"
    if lower.endswith(".zip"): return "zip"
    if any(lower.endswith(s) for s in (".tar.gz", ".tgz", ".tar.bz2", ".tbz2", ".tar.xz", ".tar")): return "tar"
    with open(path, "rb") as f:
        hdr = f.read(512)
        if hdr[:4] in (b"PK\\x03\\x04", b"PK\\x05\\x06"): return "zip"
        if hdr[:4] == b"xar!": return "pkg"
        if hdr[:2] == b"\\x1f\\x8b" or hdr[:3] == b"BZh" or hdr[:6] == b"\\xfd7zXZ\\x00": return "tar"
        f.seek(0, os.SEEK_END)
        if f.tell() >= 512:
            f.seek(-512, os.SEEK_END)
            if f.read(4) == b"koly": return "dmg"
    return "unknown"

for token in TOKENS:
    stage = tempfile.mkdtemp(prefix=f"{token}-", dir=TMP_ROOT)
    mount_point = None
    try:
        name, version, dl_url, expected_sha = fetch_cask(token)
        if not dl_url or not dl_url.lower().startswith("https://"):
            raise RuntimeError(f"Blocked non-HTTPS download URL for {name}: {dl_url}")
        print(f"→ [{name}] v{version} ({ARCH})")
        filename = os.path.basename(dl_url.split("?")[0]) or f"{token}.download"
        dest = os.path.join(stage, filename)
        subprocess.run(["/usr/bin/curl", "--proto", "=https", "--proto-redir", "=https", "--tlsv1.2", "-fL", "--progress-bar", "-o", dest, dl_url], check=True)

        if expected_sha:
            actual_sha = sha256_file(dest)
            if actual_sha != expected_sha:
                raise RuntimeError(f"SHA-256 mismatch for {name}")
            print(f"  ✓ SHA-256 verified")

        fmt = detect_format(dest)
        if fmt in ("pkg", "dmg", "zip") and not dest.lower().endswith(f".{fmt}"):
            renamed = f"{dest}.{fmt}"
            os.rename(dest, renamed)
            dest = renamed

        if fmt == "pkg":
            verify_pkg_signature(dest)
            PENDING_PKGS.append((name, dest))
            print(f"  ✓ Verified .pkg signature · queued for single admin prompt")
            continue

        if fmt == "dmg":
            mount_point = mount_dmg(dest)
            root = mount_point
        elif fmt == "zip":
            root = os.path.join(stage, "unpacked")
            os.makedirs(root, exist_ok=True)
            subprocess.run(["/usr/bin/ditto", "-x", "-k", dest, root], check=True)
        elif fmt == "tar":
            root = os.path.join(stage, "unpacked")
            os.makedirs(root, exist_ok=True)
            subprocess.run(["/usr/bin/tar", "-xf", dest, "-C", root], check=True)
        else:
            raise RuntimeError(f"Unsupported installer format for {filename}")

        app_path = find_bundle(root, "app")
        if app_path:
            subprocess.run(["/usr/bin/codesign", "--verify", app_path], check=True, stderr=subprocess.DEVNULL)
            apps_dir = "/Applications" if os.access("/Applications", os.W_OK) else os.path.expanduser("~/Applications")
            os.makedirs(apps_dir, exist_ok=True)
            target = os.path.join(apps_dir, os.path.basename(app_path))
            if os.path.exists(target):
                shutil.rmtree(target)
            subprocess.run(["/usr/bin/ditto", app_path, target], check=True)
            if has_developer_team_id(target):
                subprocess.run(["/usr/bin/xattr", "-dr", "com.apple.quarantine", target], stderr=subprocess.DEVNULL)
            print(f"  ✅ Verified & installed {os.path.basename(app_path)} to {apps_dir}")
        else:
            pkg_path = find_bundle(root, "pkg")
            if pkg_path:
                copied = os.path.join(stage, os.path.basename(pkg_path))
                shutil.copy2(pkg_path, copied)
                verify_pkg_signature(copied)
                PENDING_PKGS.append((name, copied))
                print(f"  ✓ Verified embedded .pkg signature · queued for single admin prompt")
            else:
                print(f"  ⚠️  Could not find .app or .pkg for {name}")
    except Exception as exc:
        print(f"  ❌ Failed {token}: {exc}")
    finally:
        if mount_point:
            subprocess.run(["/usr/bin/hdiutil", "detach", mount_point, "-force"], stderr=subprocess.DEVNULL)

if PENDING_PKGS:
    print(f"\\n🔐 Installing {len(PENDING_PKGS)} signed .pkg bundle(s) with ONE administrator prompt...")
    cmds = " && ".join(f"/usr/sbin/installer -pkg {shlex.quote(p)} -target /" for _, p in PENDING_PKGS)
    escaped = cmds.replace("\\\\", "\\\\\\\\").replace('"', '\\\\"')
    script = f'do shell script "{escaped}" with administrator privileges with prompt "AtiaNite needs administrator permission once to install {len(PENDING_PKGS)} signed package(s)."'
    subprocess.run(["/usr/bin/osascript", "-e", script], check=True)
    for name, _ in PENDING_PKGS:
        print(f"  ✅ Installed package: {name}")

shutil.rmtree(TMP_ROOT, ignore_errors=True)
print("\\n🎉 All done! Your Mac apps are installed in /Applications.")
PYEOF
`;
}

function downloadBootstrapScript() {
  const script = buildBootstrapScript();
  triggerDownload("Install-AtiaNite-Bundle.command", script, "application/x-sh");
}

function openHandoffModal() {
  const count = state.selectedIds.size;
  els.modalSubtitle.textContent = `Prepared unattended bundle for ${count} Mac app${count === 1 ? "" : "s"}.`;
  els.terminalSnippet.textContent = `chmod +x ~/Downloads/Install-AtiaNite-Bundle.command && ~/Downloads/Install-AtiaNite-Bundle.command`;
  els.deepLinkPreview.textContent = buildDeepLink(true);
  els.handoffModal.classList.remove("hidden");
}

function closeHandoffModal() {
  els.handoffModal.classList.add("hidden");
}

function triggerDownload(filename, content, mimeType) {
  const blob = new Blob([content], { type: mimeType });
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = filename;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

async function copyText(text, button) {
  try {
    await navigator.clipboard.writeText(text);
    const original = button.textContent;
    button.textContent = "Copied ✓";
    setTimeout(() => (button.textContent = original), 1600);
  } catch {
    button.textContent = "Select & Copy";
  }
}

function escapeHTML(str) {
  return String(str)
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#39;");
}

init();
