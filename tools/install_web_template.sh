#!/usr/bin/env bash
# Installs the Godot 4.8 web (single-threaded) export template so that
# `godot --export-release "Web" ...` can run.
#
# Usage:
#   tools/install_web_template.sh /path/to/godot_4.8_web_export_nothreads_release.zip
#   tools/install_web_template.sh              # looks for the zip in ./ or ~/Downloads
#
# Accepts either of these zip layouts (both are handled):
#   1. the template zip itself  -> godot.web.template_release.wasm32.nothreads.*
#   2. the official .tpz/export-templates zip, which nests web_nothreads_release.zip
#
# The template is copied to the platform's export template directory, which the
# Godot editor reads. `--export-release` uses the non-threaded variant, so no
# COOP/COEP headers are needed when serving the build.
set -euo pipefail

VERSION="4.8.stable"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

case "$(uname -s)" in
	Darwin) DEFAULT_TEMPLATES="$HOME/Library/Application Support/Godot/export_templates" ;;
	MINGW*|MSYS*|CYGWIN*) DEFAULT_TEMPLATES="${APPDATA:-$HOME/AppData/Roaming}/Godot/export_templates" ;;
	*) DEFAULT_TEMPLATES="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates" ;;
esac

TEMPLATES_ROOT="${GODOT_EXPORT_TEMPLATES:-$DEFAULT_TEMPLATES}"
TEMPLATES_DIR="$TEMPLATES_ROOT/$VERSION"

ZIP="${1:-}"
if [[ -z "$ZIP" ]]; then
	for candidate in \
		"$SCRIPT_DIR/../godot_4.8_web_export_nothreads_release.zip" \
		"$HOME/Downloads/godot_4.8_web_export_nothreads_release.zip" \
		"$HOME/Downloads/web_nothreads_release.zip"; do
		if [[ -f "$candidate" ]]; then
			ZIP="$candidate"
			break
		fi
	done
fi

if [[ -z "$ZIP" || ! -f "$ZIP" ]]; then
	echo "error: no template zip given and none found." >&2
	echo "       Download 'godot_4.8_web_export_nothreads_release.zip' from Google Drive" >&2
	echo "       and pass its path: tools/install_web_template.sh <zip>" >&2
	exit 1
fi

mkdir -p "$TEMPLATES_DIR"

python3 - "$ZIP" "$TEMPLATES_DIR" <<'PY'
import os
import shutil
import sys
import tempfile
import zipfile

zip_path, dest = sys.argv[1], sys.argv[2]
work = tempfile.mkdtemp(prefix="godot-web-template-")

with zipfile.ZipFile(zip_path) as archive:
    names = archive.namelist()
    nested = [n for n in names if n.endswith("web_nothreads_release.zip")]
    if nested:
        # Layout 2: the official multi-platform export template archive.
        archive.extract(nested[0], work)
        source = os.path.join(work, nested[0])
        target = os.path.join(dest, "web_nothreads_release.zip")
        shutil.copyfile(source, target)
        print("installed %s (from nested archive)" % target)
    else:
        # Layout 1: already the web template, zip it back up under its
        # canonical name so the exporter can find it.
        target = os.path.join(dest, "web_nothreads_release.zip")
        with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as out:
            for name in names:
                if name.endswith("/"):
                    continue
                with archive.open(name) as src, out.open(os.path.basename(name), "w") as dst:
                    shutil.copyfileobj(src, dst)
        print("installed %s (%d files)" % (target, len([n for n in names if not n.endswith('/')])))

shutil.rmtree(work, ignore_errors=True)
PY

echo
echo "Export templates for $VERSION now live in:"
echo "  $TEMPLATES_DIR"
ls -1 "$TEMPLATES_DIR"
