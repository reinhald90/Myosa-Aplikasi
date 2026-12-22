"""
connectors.py - Katalog "Konektor" ala Claude (v7.7.0).

Konektor = server MCP siap pakai yang bisa dipasang user dengan satu ketukan.
Katalog ini hanya menyimpan DEFINISI (bukan rahasia). Saat dipasang, entri
diteruskan ke mcp.add_server() sehingga tool-nya otomatis tersedia untuk agent
sebagai mcp__<nama>__<tool>.

Setiap konektor punya:
    id, name, desc, transport, command/args atau url, env (opsional),
    requires (catatan syarat nyata: butuh login/API key/aplikasi terpasang),
    docs (tautan), tags.

Tidak ada klaim palsu: kalau `requires` terisi, UI menampilkan bahwa konektor
butuh langkah tambahan (login OAuth / API key / aplikasi) sebelum tool bekerja.
"""
from __future__ import annotations

CATALOG: list[dict] = [
    {
        "id": "blender",
        "name": "Blender",
        "desc": "Kontrol Blender: buat/ubah model 3D, tekstur, cari model & tekstur, "
                "impor dari URL. (Server MCP stdio via npx blender-mcp.)",
        "transport": "stdio",
        "command": "node",
        "args": ["/root/.npm/_npx/dd2a05c40f680acd/node_modules/blender-mcp/dist/index.js"],
        "env": {"BLENDER_EXECUTABLE": "blender"},
        "note": "npx blender-mcp gagal di server ini (shebang .bin rusak); "
                "konektor memakai node langsung ke dist/index.js.",
        "requires": "Blender harus terpasang di server (perintah `blender`). "
                    "Tanpa itu tool akan gagal 'blender not found'.",
        "docs": "https://www.npmjs.com/package/blender-mcp",
        "tags": ["3d", "desain", "lokal"],
    },
    {
        "id": "canva",
        "name": "Canva",
        "desc": "Canva MCP resmi lewat bridge OAuth lokal: kelola desain, folder, "
                "aset, template, ekspor. (npx canva-mcp serve)",
        "transport": "stdio",
        "command": "npx",
        "args": ["-y", "canva-mcp", "serve"],
        "env": {},
        "requires": "Butuh login OAuth Canva sekali: jalankan `npx canva-mcp login` "
                    "di server lalu setujui di browser. Tanpa itu tool gagal.",
        "docs": "https://github.com/AmoureuxID/canva-mcp",
        "tags": ["desain", "oauth"],
        "oauth": True,
    },
    {
        "id": "filesystem",
        "name": "Filesystem",
        "desc": "Baca/tulis berkas di folder yang diizinkan (server MCP resmi "
                "filesystem).",
        "transport": "stdio",
        "command": "npx",
        "args": ["-y", "@modelcontextprotocol/server-filesystem", "/root"],
        "env": {},
        "requires": "",
        "docs": "https://github.com/modelcontextprotocol/servers",
        "tags": ["berkas", "lokal"],
    },
    {
        "id": "github",
        "name": "GitHub",
        "desc": "Akses repo, issue, PR, dan berkas GitHub lewat server MCP GitHub.",
        "transport": "stdio",
        "command": "npx",
        "args": ["-y", "@modelcontextprotocol/server-github"],
        "env": {"GITHUB_PERSONAL_ACCESS_TOKEN": "${VAULT:github_token}"},
        "requires": "Simpan token GitHub di Vault dengan nama `github_token`.",
        "docs": "https://github.com/modelcontextprotocol/servers",
        "tags": ["git", "kode"],
    },
    {
        "id": "memory",
        "name": "Memory (knowledge graph)",
        "desc": "Graf pengetahuan persisten untuk agent (entitas + relasi).",
        "transport": "stdio",
        "command": "npx",
        "args": ["-y", "@modelcontextprotocol/server-memory"],
        "env": {},
        "requires": "",
        "docs": "https://github.com/modelcontextprotocol/servers",
        "tags": ["memori"],
    },
    {
        "id": "fetch",
        "name": "Fetch (web)",
        "desc": "Ambil & konversi halaman web jadi markdown untuk dibaca agent.",
        "transport": "stdio",
        "command": "npx",
        "args": ["-y", "mcp-server-fetch"],
        "env": {},
        "requires": "",
        "docs": "https://github.com/modelcontextprotocol/servers",
        "tags": ["web"],
    },
    {
        "id": "time",
        "name": "Time",
        "desc": "Zona waktu & konversi waktu.",
        "transport": "stdio",
        "command": "npx",
        "args": ["-y", "@modelcontextprotocol/server-time"],
        "env": {},
        "requires": "",
        "docs": "https://github.com/modelcontextprotocol/servers",
        "tags": ["utilitas"],
    },
]


def list_catalog() -> list[dict]:
    return [dict(c) for c in CATALOG]


def get(cid: str) -> dict | None:
    for c in CATALOG:
        if c.get("id") == cid:
            return dict(c)
    return None


def to_server(cid: str, name: str = "") -> dict:
    """Ubah entri katalog jadi config server MCP (untuk mcp.add_server)."""
    c = get(cid)
    if not c:
        raise ValueError(f"konektor tidak ada: {cid}")
    return {
        "name": (name or c["id"]).strip(),
        "transport": c["transport"],
        "command": c.get("command", ""),
        "args": list(c.get("args") or []),
        "env": dict(c.get("env") or {}),
        "url": c.get("url", ""),
        "headers": {},
        "enabled": True,
    }
