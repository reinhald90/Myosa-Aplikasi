"""Buat ikon launcher Android Myosa dari logo resmi.

- Legacy icon (mipmap-*/ic_launcher.png): logo di tengah kanvas persegi
  dengan latar charcoal Myosa.
- Adaptive icon: foreground = logo (aman di dalam safe zone 66/108),
  background = warna charcoal Myosa; monochrome = siluet logo.
Logo tidak diubah bentuknya, hanya diskalakan dan diletakkan.
"""
from pathlib import Path

from PIL import Image

SRC = Path("/root/Myosa-Agent/logo.png")
RES = Path("/root/myosa-app/app/android/app/src/main/res")
BG = (16, 16, 20, 255)  # charcoal gelap sesuai tema Ag.bg
DENSITIES = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}


def logo() -> Image.Image:
    return Image.open(SRC).convert("RGBA")


def fit(img: Image.Image, box: int) -> Image.Image:
    """Skalakan proporsional agar muat dalam kotak box x box."""
    w, h = img.size
    scale = min(box / w, box / h)
    return img.resize((max(1, int(w * scale)), max(1, int(h * scale))), Image.LANCZOS)


def on_square(size: int, logo_ratio: float) -> Image.Image:
    canvas = Image.new("RGBA", (size, size), BG)
    lg = fit(logo(), int(size * logo_ratio))
    canvas.alpha_composite(lg, ((size - lg.width) // 2, (size - lg.height) // 2))
    return canvas


def main() -> None:
    for dens, size in DENSITIES.items():
        d = RES / f"mipmap-{dens}"
        d.mkdir(parents=True, exist_ok=True)
        # legacy launcher: logo memenuhi ~68% kanvas
        on_square(size, 0.68).convert("RGB").save(d / "ic_launcher.png")
        # foreground adaptive: kanvas 108dp, logo di dalam safe zone ~62%
        fg_size = int(size * 108 / 48)
        fg = Image.new("RGBA", (fg_size, fg_size), (0, 0, 0, 0))
        lg = fit(logo(), int(fg_size * 0.62))
        fg.alpha_composite(lg, ((fg_size - lg.width) // 2, (fg_size - lg.height) // 2))
        fg.save(d / "ic_launcher_foreground.png")
        # monochrome (Android 13 themed icon): siluet putih dari alpha logo
        mono = Image.new("RGBA", fg.size, (0, 0, 0, 0))
        alpha = fg.split()[3]
        white = Image.new("RGBA", fg.size, (255, 255, 255, 255))
        white.putalpha(alpha)
        mono.alpha_composite(white)
        mono.save(d / "ic_launcher_monochrome.png")
        print(f"{dens}: legacy {size}px, adaptive {fg_size}px")


if __name__ == "__main__":
    main()
