"""Screenshot layar Myosa App terbaru lewat build web + Chromium headless."""
import asyncio
import hashlib
import json
import os
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

from playwright.async_api import async_playwright

OUT = Path("/root/myosa-app/shots")
OUT.mkdir(exist_ok=True)
PORT = 8099
W, H = 430, 900
TOKEN = Path(os.path.expanduser("~/.myosa-app/token.txt")).read_text().strip()
BASE = "http://127.0.0.1:8787"
CHROME = "/root/.cache/ms-playwright/chromium-1259/chrome-linux64/chrome"

VIEWS = [
    ("01-chat", ""),
    ("02-agent", "?view=agent"),
    ("03-files", "?view=files"),
    ("04-terminal", "?view=terminal"),
    ("05-vps", "?view=vps"),
    ("06-settings", "?view=settings"),
    ("07-about", "?view=about"),
    ("08-phone", "?view=phone"),
]


def api(path, method="GET", body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method)
    req.add_header("X-Token", TOKEN)
    req.add_header("Content-Type", "application/json")
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.loads(r.read().decode())


def digest(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()[:12]


async def main():
    rows = api("/api/sessions")["sessions"]
    sid = rows[0]["id"] if rows else api("/api/sessions", "POST")["id"]
    msgs = len(api(f"/api/sessions/{sid}").get("messages") or [])
    print("sesi:", sid, "| pesan:", msgs)

    srv = subprocess.Popen(
        [sys.executable, "-m", "http.server", str(PORT)],
        cwd="/root/myosa-app/app/build/web",
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    time.sleep(1.5)
    hasil = {}
    try:
        async with async_playwright() as p:
            b = await p.chromium.launch(executable_path=CHROME, args=["--no-sandbox"])
            ctx = await b.new_context(viewport={"width": W, "height": H},
                                      device_scale_factor=2)
            page = await ctx.new_page()
            await page.add_init_script(f"""
              localStorage.setItem('flutter.myosa.baseUrl', JSON.stringify({BASE!r}));
              localStorage.setItem('flutter.myosa.token', JSON.stringify({TOKEN!r}));
              localStorage.setItem('flutter.myosa.session', JSON.stringify({sid!r}));
              localStorage.setItem('flutter.myosa.primaryUrl', JSON.stringify({BASE!r}));
            """)
            await page.goto(f"http://127.0.0.1:{PORT}/", wait_until="networkidle")
            await page.wait_for_timeout(9000)

            for name, query in VIEWS:
                await page.goto(f"http://127.0.0.1:{PORT}/{query}",
                                wait_until="networkidle")
                await page.wait_for_timeout(7000)
                fp = OUT / f"{name}.png"
                await page.screenshot(path=str(fp))
                hasil[name] = digest(fp)
                print(f"  {name}: {hasil[name]} ({fp.stat().st_size} byte)")

            await b.close()
    finally:
        srv.terminate()

    unik = len(set(hasil.values()))
    print(f"\n{unik} layar berbeda dari {len(hasil)} tangkapan")
    return 0 if unik >= 6 else 1


raise SystemExit(asyncio.run(main()))
