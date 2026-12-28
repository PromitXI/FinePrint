#!/usr/bin/env python3
"""Package the approved icon at macOS resolutions, preserving transparency."""
from pathlib import Path
import struct
import subprocess

root = Path(__file__).resolve().parent
iconset = root / ".build" / "iconset"
iconset.mkdir(parents=True, exist_ok=True)
chunks = []
for tag, size in [("icp4", 16), ("icp5", 32), ("icp6", 64), ("ic07", 128), ("ic08", 256), ("ic09", 512), ("ic10", 1024)]:
    path = iconset / f"{size}.png"
    subprocess.run(["/usr/bin/sips", "-z", str(size), str(size), str(root / "AppIcon.png"), "--out", str(path)], check=True, stdout=subprocess.DEVNULL)
    data = path.read_bytes()
    chunks.append(tag.encode() + struct.pack(">I", len(data) + 8) + data)
body = b"".join(chunks)
(root / "AppIcon.icns").write_bytes(b"icns" + struct.pack(">I", len(body) + 8) + body)
print("Created AppIcon.icns from AppIcon.png.")
