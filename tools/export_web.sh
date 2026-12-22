#!/usr/bin/env bash
# Builds the playable web version into build/web/.
#
#   tools/export_web.sh                 # uses `godot` from PATH
#   GODOT=/path/to/Godot tools/export_web.sh
#
# Requires the Godot 4.8 web export template; install it once with
#   tools/install_web_template.sh <godot_4.8_web_export_nothreads_release.zip>
set -euo pipefail

GODOT="${GODOT:-godot}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$PROJECT_DIR/build/web"
PRESET="Web"

if ! command -v "$GODOT" >/dev/null 2>&1; then
	echo "error: '$GODOT' not found. Set GODOT=/path/to/godot-4.8 or add it to PATH." >&2
	exit 1
fi

echo "Godot:   $("$GODOT" --headless --version 2>/dev/null || echo unknown)"
echo "Project: $PROJECT_DIR"

mkdir -p "$OUT_DIR"

# Import assets first: a headless export of a freshly cloned project otherwise
# fails on unimported resources.
"$GODOT" --headless --path "$PROJECT_DIR" --import >/dev/null 2>&1 || true

"$GODOT" --headless --path "$PROJECT_DIR" --export-release "$PRESET" "$OUT_DIR/index.html"

# Same post-processing as CI: the game pack gets a unique name so browsers
# cannot keep serving a previous build out of their cache.
BUILD_ID="${BUILD_ID:-$(git -C "$PROJECT_DIR" rev-parse --short=8 HEAD 2>/dev/null || echo dev)}"
python3 "$PROJECT_DIR/tools/stamp_web_build.py" "$BUILD_ID" "$OUT_DIR"

echo
echo "Build written to $OUT_DIR:"
ls -1sh "$OUT_DIR"
echo
echo "Play it with:  tools/serve_web.sh   (then open http://localhost:8060)"
