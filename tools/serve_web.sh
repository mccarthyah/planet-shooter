#!/usr/bin/env bash
# Serves the exported web build on http://localhost:8060 (and 0.0.0.0 so it also
# works from a container / remote sandbox preview).
#
# The single-threaded web template does not need COOP/COEP headers, so a plain
# static file server is enough.
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${1:-$PROJECT_DIR/build/web}"
PORT="${PORT:-8060}"

if [[ ! -f "$BUILD_DIR/index.html" ]]; then
	echo "error: $BUILD_DIR/index.html not found - run tools/export_web.sh first." >&2
	exit 1
fi

echo "Serving $BUILD_DIR on http://localhost:$PORT"
exec python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$BUILD_DIR"
