"""Ikon notifikasi Android Myosa (monokrom, siluet putih transparan).

Android menampilkan small icon sebagai siluet, jadi bentuk logo resmi
dipakai apa adanya (tanpa mengubah identitasnya), hanya diwarnai putih.
"""
from pathlib import Path

from PIL import Image

SRC = Path("/root/Myosa-Agent/logo.png")
RES = Path("/root/myosa-app/app/android/app/src/main/res")
DENSITIES = {"mdpi": 24, "hdpi": 36, "xhdpi": 48, "xxhdpi": 72, "xxxhdpi": 96}


def main() -> None:
    src = Image.open(SRC).convert("RGBA")
    for dens, size in DENSITIES.items():
        d = RES / f"drawable-{dens}"
        d.mkdir(parents=True, exist_ok=True)
        w, h = src.size
        scale = min(size / w, size / h)
        lg = src.resize((max(1, int(w * scale)), max(1, int(h * scale))), Image.LANCZOS)
        out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        white = Image.new("RGBA", lg.size, (255, 255, 255, 255))
        white.putalpha(lg.split()[3])
        out.alpha_composite(white, ((size - lg.width) // 2, (size - lg.height) // 2))
        out.save(d / "ic_stat_myosa.png")
        print(f"{dens}: {out.size}")


if __name__ == "__main__":
    main()
