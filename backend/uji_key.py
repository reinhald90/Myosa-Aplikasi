"""Uji semua API key di ~/.myosa/.env.local terhadap provider masing-masing.

Hanya mencetak status HTTP, tidak pernah mencetak nilai key.
"""
import json
import os
import urllib.error
import urllib.request

ENV = os.path.expanduser("~/.myosa/.env.local")

# nama variabel -> (base_url, model)
PETA = {
    "BORN_API_KEY":  ("https://inference.freepi.ai/v1", "deepseek-v4.1-flash"),
    "NOTBOK_API_KEY": ("https://dkey.my.id/v1", "dkey/deepseek-v4.1-flash"),
    "NOK_API_KEY":   ("https://xeontecnology.online/openai/v1", "deepseek-v4.1-flash"),
    "XEON_API_KEY":  ("https://xeontecnology.online/openai/v1", "deepseek-v4.1-flash"),
    "TEST_API_KEY":  ("https://api.maikaverse.cv/v1", "dkey/dk/glm-5.3"),
    "VOIC_API_KEY":  ("https://bansos.gratis/v1", "claude-fable-5.2"),
}


def baca_env() -> dict:
    d = {}
    for line in open(ENV, errors="replace"):
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        d[k.strip()] = v.strip().strip('"').strip("'")
    return d


def uji(base: str, key: str, model: str) -> tuple[int, str]:
    body = json.dumps({
        "model": model,
        "messages": [{"role": "user", "content": "Balas satu kata: halo"}],
        "max_tokens": 12,
    }).encode()
    req = urllib.request.Request(
        f"{base}/chat/completions", data=body, method="POST",
        headers={"Content-Type": "application/json", "Authorization": f"Bearer {key}"})
    try:
        with urllib.request.urlopen(req, timeout=40) as r:
            data = json.loads(r.read())
            txt = data["choices"][0]["message"]["content"]
            return r.status, txt[:80].replace("\n", " ")
    except urllib.error.HTTPError as e:
        return e.code, e.read()[:120].decode("utf-8", "replace")
    except Exception as e:
        return 0, f"{type(e).__name__}: {e}"


if __name__ == "__main__":
    env = baca_env()
    for nama, (base, model) in PETA.items():
        key = env.get(nama, "")
        if not key:
            print(f"{nama:16} -> key kosong, dilewati")
            continue
        host = base.split("/")[2]
        code, pesan = uji(base, key, model)
        tanda = "OK" if code == 200 else "GAGAL"
        print(f"{nama:16} {host:32} [{model[:24]:24}] http={code:3} {tanda}  {pesan[:70]}")
