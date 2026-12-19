"""Uji tool server nyata lewat engine.run_tool (bukan tiruan)."""
import json

import engine

s = engine.Session(id="uji", workdir="/root", perm=3)
gagal = []


def call(tool, **args):
    out = engine.run_tool(s, tool, json.dumps(args))
    ok = not out.startswith(("ERROR", "DITOLAK", "DIBLOKIR"))
    head = out.splitlines()[0][:90] if out else "(kosong)"
    print(f"{'ok  ' if ok else 'FAIL'} {tool}: {head}")
    if not ok:
        gagal.append(tool)
    return out


call("system_info")
call("port_list")
call("top_procs", by="mem")
call("git_status", path="/root/myosa-app")
call("find_files", **{"name": "*.dart"}, path="/root/myosa-app/app/lib")
call("calc", expr="(1080*2400)/3")
call("hash_file", path="/root/myosa-app/backend/main.py")
call("service_status", **{"name": "myosa-backend"})
call("log_tail", service="myosa-backend", lines=3)
call("du_top", path="/root")
call("note_add", text="uji engine tool dari uji_engine.py")
call("note_list")
call("doctor")

# docker_ps: kalau docker memang tidak terpasang, ERROR adalah jawaban yang benar.
out = engine.run_tool(s, "docker_ps", "{}")
docker_ok = out.startswith("ERROR: docker tidak terpasang") or not out.startswith("ERROR")
print(f"{'ok  ' if docker_ok else 'FAIL'} docker_ps (jujur): {out[:70]}")
if not docker_ok:
    gagal.append("docker_ps")

# tool yang harus menolak
for bad_tool, bad_args in [
    ("log_tail", {"file": "/etc/passwd"}),
    ("service_status", {"name": "x; rm -rf /"}),
    ("calc", {"expr": "__import__('os').system('id')"}),
    ("find_files", {"name": "*.py; rm -rf /"}),
    ("ssh", {"host": "tidak-ada", "cmd": "ls"}),
]:
    out = engine.run_tool(s, bad_tool, json.dumps(bad_args))
    ok = out.startswith("ERROR")
    print(f"{'ok  ' if ok else 'FAIL'} tolak {bad_tool}: {out[:70]}")
    if not ok:
        gagal.append(f"tolak:{bad_tool}")

print(f"\n{'LULUS' if not gagal else 'GAGAL: ' + ', '.join(gagal)}")
