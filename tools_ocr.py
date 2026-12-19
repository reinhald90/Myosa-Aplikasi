"""OCR tiap screenshot untuk membuktikan isi layar nyata."""
import sys
from pathlib import Path

import pytesseract
from PIL import Image

paths = sorted(Path("/root/myosa-app/shots").glob("0[1-8]-*.png"))
for p in paths:
    im = Image.open(p).convert("L")
    im = im.resize((im.width * 2, im.height * 2))
    txt = pytesseract.image_to_string(im, lang="eng")
    lines = [ln.strip() for ln in txt.splitlines() if ln.strip()]
    print(f"\n=== {p.name} ({len(lines)} baris teks)")
    for ln in lines[:14]:
        print("   ", ln[:90])
