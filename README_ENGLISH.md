<div align="center">

# Myosa App — Source Code

**Android client (Flutter) + FastAPI backend for an AI assistant that works on your server.**

This is the **source repository**. Ready-to-install APKs are published separately in
[**Myosa-Rilis**](https://github.com/reinhald90/Myosa-Rilis/releases/latest).

[![APK](https://img.shields.io/badge/APK-Myosa--Rilis-3DDC84?style=flat-square&logo=android&logoColor=white)](https://github.com/reinhald90/Myosa-Rilis/releases/latest)
[![Flutter](https://img.shields.io/badge/flutter-3.24%2B-02569B?style=flat-square&logo=flutter&logoColor=white)](#requirements)
[![Backend](https://img.shields.io/badge/backend-FastAPI%202.0.0-009688?style=flat-square&logo=fastapi&logoColor=white)](#backend)
[![License](https://img.shields.io/badge/license-MIT-7C6CF0?style=flat-square)](#license)

**Languages:** [Indonesia](README.md) · [English](README_ENGLISH.md) · [Español](README_ES.md) · [日本語](README_JA.md) · [中文](README_ZH.md)

</div>

---

## Repository layout

| Path | Contents |
|---|---|
| `app/` | Flutter Android client (Dart, 34 source files) |
| `backend/` | FastAPI server: agent loop, tools, approvals, history |
| `shots/` | UI screenshots used in documentation |

## Screenshots

<div align="center">

  <img src="https://raw.githubusercontent.com/reinhald90/Myosa-Rilis/main/screenshots/01-chat.png" width="190" alt="01-chat">
  <img src="https://raw.githubusercontent.com/reinhald90/Myosa-Rilis/main/screenshots/02-agent.png" width="190" alt="02-agent">
  <img src="https://raw.githubusercontent.com/reinhald90/Myosa-Rilis/main/screenshots/03-files.png" width="190" alt="03-files">
  <img src="https://raw.githubusercontent.com/reinhald90/Myosa-Rilis/main/screenshots/04-terminal.png" width="190" alt="04-terminal">
  <img src="https://raw.githubusercontent.com/reinhald90/Myosa-Rilis/main/screenshots/05-vps.png" width="190" alt="05-vps">
  <img src="https://raw.githubusercontent.com/reinhald90/Myosa-Rilis/main/screenshots/06-settings.png" width="190" alt="06-settings">
  <img src="https://raw.githubusercontent.com/reinhald90/Myosa-Rilis/main/screenshots/07-about.png" width="190" alt="07-about">
  <img src="https://raw.githubusercontent.com/reinhald90/Myosa-Rilis/main/screenshots/08-phone.png" width="190" alt="08-phone">

</div>

---

## Latest release — 1.8.1 (build 13)

| Feature | Detail |
|---|---|
| **Claude-style command card** | `⏺ Bash(ls -la)` with `⎿` output gutter, pulsing bullet, syntax-tinted args, colored diff |
| **Long Dynamic Island** | Full-width phone-control panel with action history chips and duration |
| **Local notifications** | Answer ready, approval needed, phone control active |
| **Command Palette** | One searchable entry point for every chat action |
| **GitHub integration** | Repo info, open PRs, file browser, file preview, issue creation (server-side token) |
| **Five features** | In-chat search, Markdown export, model picker, prompt library, text size |

APK: `myosa-agent-1.8.1.apk` — sha256 `876d4557572b07386cf2fa2c7b0cce29765b0c8f6118dc32a28c313340abcf44`

## Backend 2.0.0 — performance work

| Optimisation | Measured effect |
|---|---|
| **uvloop + httptools** | Faster event loop and HTTP parser |
| **GZipMiddleware** (min 1 KB) | 11.9 KB list → 2.2 KB (**−82%**) |
| **orjson** | Faster JSON serialisation, automatic fallback |
| **Provider client cache** | Connection pool reused, no repeated TLS handshake |
| **System prompt cache** | 3.3 µs → 0.5 µs per agent step (**−83%**) |

Median latency, before → after: `/health` 1.4 → 1.0 ms · `/api/info` 1.5 → 1.1 ms ·
`/api/sessions` 4.2 → 3.3 ms · `/api/files` 4.5 → 3.1 ms.

## Build the app

```bash
cd app
flutter pub get
flutter analyze          # clean
flutter test             # 74 tests
flutter build apk --release
```

## Run the backend

```bash
cd backend
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
uvicorn main:app --host 127.0.0.1 --port 8787 --loop uvloop --http httptools
```

The auth token is generated automatically at `~/.myosa-app/token.txt`.

## Test the backend

```bash
cd backend
for t in uji_*.py; do python3 "$t" || echo "FAILED $t"; done
```

## Security

- Every system-changing action requires explicit approval in the app.
- Hard rules permissions cannot override: delete root/home, format disks, shut down
  the server, disable SSH/firewall, delete accounts, delete logs.
- An auth token is required for every REST endpoint and WebSocket channel.
- Provider API keys are stored on the server, never bundled into the APK.

---

<div align="center">

**Built and maintained by [Azure Tech](https://github.com/reinhald90) · [@reinhald90](https://github.com/reinhald90)**

</div>
