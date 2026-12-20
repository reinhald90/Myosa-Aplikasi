"""Splash native Android Myosa: logo resmi di latar charcoal.

Membuat drawable/launch_logo.png per density dari logo resmi, dipakai oleh
launch_background.xml (drawable dan drawable-v21).
"""
from pathlib import Path

from PIL import Image

SRC = Path("/root/Myosa-Agent/logo.png")
RES = Path("/root/myosa-app/app/android/app/src/main/res")
DENSITIES = {"mdpi": 160, "hdpi": 240, "xhdpi": 320, "xxhdpi": 480, "xxxhdpi": 640}


def fit(img: Image.Image, box: int) -> Image.Image:
    w, h = img.size
    scale = min(box / w, box / h)
    return img.resize((max(1, int(w * scale)), max(1, int(h * scale))), Image.LANCZOS)


def main() -> None:
    for dens, width in DENSITIES.items():
        d = RES / f"drawable-{dens}"
        d.mkdir(parents=True, exist_ok=True)
        lg = fit(Image.open(SRC).convert("RGBA"), width)
        lg.save(d / "launch_logo.png")
        print(f"{dens}: {lg.size}")


if __name__ == "__main__":
    main()
