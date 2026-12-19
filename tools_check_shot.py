"""Periksa isi screenshot: apakah layar benar-benar dirender (bukan blank)."""
import sys
from pathlib import Path

from PIL import Image

for path in sorted(Path("/root/myosa-app/shots").glob("*.png")):
    im = Image.open(path).convert("RGB")
    colors = im.getcolors(maxcolors=1_000_000) or []
    colors.sort(reverse=True)
    top = colors[0][1] if colors else None
    share = (colors[0][0] / (im.width * im.height)) if colors else 0
    print(f"{path.name}: {im.width}x{im.height}, {len(colors)} warna, "
          f"dominan {top} = {share:.1%}")
    # apakah ada teks terang (piksel > 200 di semua kanal)?
    px = im.load()
    bright = 0
    for y in range(0, im.height, 4):
        for x in range(0, im.width, 4):
            r, g, b = px[x, y]
            if r > 190 and g > 190 and b > 190:
                bright += 1
    total = (im.height // 4) * (im.width // 4)
    print(f"   piksel terang: {bright}/{total} = {bright/total:.2%}")
