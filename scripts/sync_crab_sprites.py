#!/usr/bin/env python3
"""Sync the embedded crab sprite sheet in CrabSprites.swift from the crabs repo.

Usage: uv run scripts/sync_crab_sprites.py [path/to/crabs] [--check]
"""
import base64, json, re, sys
from pathlib import Path

args = [a for a in sys.argv[1:] if a != "--check"]
check = "--check" in sys.argv[1:]
root = Path(__file__).resolve().parent.parent
crabs = Path(args[0]) if args else root / "../crabs"
swift = root / "Sources/Vidrio/Panes/CrabSprites.swift"
src = swift.read_text()

# The manifest uses slugs; Swift uses display names. Both must agree.
manifest = json.loads((crabs / "assets/sprites/manifest.json").read_text())
names = re.search(r"static let names = \[(.*?)\]", src).group(1)
swift_names = [n.lower().replace(" ", "-") for n in re.findall(r'"([^"]+)"', names)]
width = int(re.search(r"static let width = (\d+)", src).group(1))
height = int(re.search(r"height = (\d+)", src).group(1))
if (manifest["names"] != swift_names or manifest["frame_width"] != width
        or manifest["frame_height"] != height):
    sys.exit(f"manifest mismatch: {manifest['names']} {manifest['frame_width']}x"
             f"{manifest['frame_height']} vs Swift {swift_names} {width}x{height}")

b64 = base64.b64encode((crabs / "assets/sprites/sheet.png").read_bytes()).decode()
body = "\n".join("        " + b64[i:i + 100] for i in range(0, len(b64), 100))
pat = re.compile(r'(sheetBase64 = """\n)(.*?)(\n        """)', re.S)
if not pat.search(src):
    sys.exit("sheetBase64 blob not found")
new = pat.sub(lambda m: m.group(1) + body + m.group(3), src, count=1)
if check:
    sys.exit(0 if new == src else "CrabSprites.swift blob differs from crabs sheet.png")
swift.write_text(new)
