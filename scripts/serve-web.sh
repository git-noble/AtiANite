#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PORT="${1:-8787}"

cp "$ROOT_DIR/shared/catalog.json" "$ROOT_DIR/web/catalog.json"
echo "🌐 Serving AtiaNite (by AtiA) Web Picker at http://localhost:$PORT"
cd "$ROOT_DIR/web"
python3 -m http.server "$PORT"
