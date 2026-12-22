"""Uji Myosa Backend V3.0.0: versions, info, tasks, events, devices,
automation, workspace, tool V3."""
import json
import os
import sys
import urllib.error
import urllib.request
from pathlib import Path

BASE = "http://127.0.0.1:8787"
TOKEN = Path(os.path.expanduser("~/.myosa-app/token.txt")).read_text().strip()
hasil = []


def cek(nama, ok, detail=""):
    hasil.append((nama, ok, detail))
    print(("ok   " if ok else "FAIL ") + nama + ((" — " + str(detail)) if detail else ""))


def call(path, method="GET", body=None, token=TOKEN):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method)
    if token:
        req.add_header("X-Token", token)
    req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, json.loads(r.read().decode())
    except urllib.error.HTTPError as e:
        try:
            return e.code, json.loads(e.read().decode())
        except Exception:
            return e.code, {}


def main():
    # ---- versi
    st, h = call("/health", token="")
    cek("health: backend >= 3.0.0", str(h.get("version", "")).startswith("3."), h.get("version"))
    cek("health: api v3 + engine 2 + app 7.0.0",
        h.get("api_version") == "v3" and h.get("engine_version") == 2
        and str(h.get("app_version", "")).startswith(("7.", "8.")), h.get("api_version"))
    st, i = call("/api/info")
    cek("info: versions lengkap", str(i.get("versions", {}).get("backend", "")).startswith("3.")
        and i.get("versions", {}).get("api") == "v3")
    cek("info: capabilities dari tabel nyata",
        i.get("capabilities", {}).get("count", 0) >= 20, i.get("capabilities", {}).get("count"))
    cek("info: devices & tasks ada", "devices" in i and "tasks" in i)
    st, v = call("/api/versions")
    cek("versions + changelog", st == 200 and len(v.get("changelog", [])) >= 1 and v["changelog"][0]["version"].startswith("3."))

    # ---- tasks
    st, t = call("/api/tasks", "POST", {"kind": "automation", "title": "Uji task",
                                        "args": {"a": 1}})
    tid = (t.get("task") or {}).get("id")
    cek("task dibuat", st == 200 and bool(tid), tid)
    st, t = call(f"/api/tasks/{tid}/step", "POST",
                 {"label": "Importing image 1 of 3", "status": "running"})
    cek("task step tercatat", st == 200 and len(t["task"]["events"]) == 1)
    st, t = call(f"/api/tasks/{tid}", "POST", {"status": "running"})
    cek("task status running", st == 200 and t["task"]["status"] == "running")
    st, t = call(f"/api/tasks/{tid}", "POST", {"status": "ngawur"})
    cek("task status ngawur ditolak", st == 400, st)
    st, t = call(f"/api/tasks/{tid}/cancel", "POST")
    cek("task cancel", st == 200 and t["task"]["status"] == "cancelled")
    st, t = call(f"/api/tasks/{tid}", "POST", {"status": "completed", "result": "ok"})
    cek("task selesai + hasil", st == 200 and t["task"]["result"] == "ok")
    st, l = call("/api/tasks")
    cek("task daftar + statistik", any(x["id"] == tid for x in l["tasks"]) and "stats" in l)
    st, g = call("/api/tasks/tidakada")
    cek("task tak ada -> 404", st == 404, st)

    # ---- events
    st, e = call("/api/events")
    cek("events ber-ID + seq", st == 200 and all("seq" in x for x in e["events"]))
    cek("events menyertakan task.step",
        any(x["type"] == "task.step" for x in e["events"]))
    seq = e["last_seq"]
    st, e2 = call(f"/api/events?since={seq}")
    cek("events since=last -> kosong", st == 200 and e2["count"] == 0)

    # ---- devices
    st, d = call("/api/devices")
    cek("devices daftar (boleh kosong)", st == 200 and isinstance(d.get("devices"), list))
    cek("devices menyertakan status", "status" in d)

    # ---- automation
    st, a = call("/api/automation")
    cek("automation: tabel tool V3", st == 200 and "device.info" in a.get("tools", {}))
    cek("automation: grup apps & automation",
        "apps" in a.get("capabilities", {}).get("groups", {})
        and "automation" in a.get("capabilities", {}).get("groups", {}))

    # ---- workspace
    st, w = call("/api/workspace?session_id=uji-v3")
    cek("workspace: hitung lampiran", st == 200 and "attachments_total" in w
        and "storage" in w, w.get("attachments_total"))

    # ---- auth
    cek("tasks tanpa token ditolak", call("/api/tasks", token="")[0] == 401)
    cek("events tanpa token ditolak", call("/api/events", token="")[0] == 401)
    cek("devices tanpa token ditolak", call("/api/devices", token="")[0] == 401)

    ok = sum(1 for _, o, _ in hasil if o)
    print(f"\n{ok}/{len(hasil)} lulus")
    return 0 if ok == len(hasil) else 1


if __name__ == "__main__":
    sys.exit(main())
