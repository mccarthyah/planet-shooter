#!/usr/bin/env python3
"""Give the exported web build a unique, cache-busted game pack.

GitHub Pages serves assets with a cache lifetime of its own, so after a deploy
the browser can happily keep running the previous index.pck for a while - the
page looks loaded, but the game code inside it is old. The HTML is handled by
web/game.js (which reloads into "<page>?b=<build>" once a newer build.json
appears), while the pack is referenced from GODOT_CONFIG and therefore has to be
renamed here:

  * index.pck                     -> index.<build>.pck
  * GODOT_CONFIG.mainPack         -> index.<build>.pck
  * GODOT_CONFIG.fileSizes        -> same, so the loading bar keeps its size
  * build.json                    -> {"build": "<build>"} for the page's check

Usage: tools/stamp_web_build.py <build-id> [export-dir]
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

CONFIG_KEY = '"canvasResizePolicy"'
PACK_NAME = "index.pck"


def find_config_object(html: str) -> tuple[int, int]:
    """Returns the [start, end) span of the GODOT_CONFIG object literal."""
    key = html.find(CONFIG_KEY)
    if key < 0:
        raise SystemExit("stamp: could not find GODOT_CONFIG in index.html")
    start = html.rfind("{", 0, key)
    if start < 0:
        raise SystemExit("stamp: could not find the start of GODOT_CONFIG")
    depth = 0
    in_string = False
    escaped = False
    for index in range(start, len(html)):
        char = html[index]
        if in_string:
            if escaped:
                escaped = False
            elif char == "\\":
                escaped = True
            elif char == '"':
                in_string = False
            continue
        if char == '"':
            in_string = True
        elif char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
            if depth == 0:
                return start, index + 1
    raise SystemExit("stamp: GODOT_CONFIG object is never closed")


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        raise SystemExit("usage: stamp_web_build.py <build-id> [export-dir]")
    build = argv[1].strip()
    if not build:
        raise SystemExit("stamp: empty build id")
    web = Path(argv[2] if len(argv) > 2 else "build/web")

    html_path = web / "index.html"
    pack_path = web / PACK_NAME
    if not html_path.is_file():
        raise SystemExit(f"stamp: {html_path} is missing")
    if not pack_path.is_file():
        raise SystemExit(f"stamp: {pack_path} is missing")

    stamped_pack = web / f"index.{build}.pck"
    if stamped_pack.exists():
        stamped_pack.unlink()
    pack_path.rename(stamped_pack)

    html = html_path.read_text(encoding="utf-8")
    start, end = find_config_object(html)
    config = json.loads(html[start:end])
    config["mainPack"] = stamped_pack.name
    sizes = config.get("fileSizes")
    if isinstance(sizes, dict) and PACK_NAME in sizes:
        sizes[stamped_pack.name] = sizes.pop(PACK_NAME)
        config["fileSizes"] = sizes
    html = html[:start] + json.dumps(config, separators=(",", ":")) + html[end:]
    html_path.write_text(html, encoding="utf-8")

    (web / "build.json").write_text(json.dumps({"build": build}) + "\n", encoding="utf-8")

    if not stamped_pack.is_file() or config["mainPack"] not in html:
        raise SystemExit("stamp: rewriting the export failed")
    print(f"stamp: build {build} -> {stamped_pack.name}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
