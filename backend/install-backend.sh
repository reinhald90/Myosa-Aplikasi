#!/usr/bin/env bash
# Pasang backend Myosa App di VPS baru.
# Pemakaian:  sudo bash install-backend.sh
set -euo pipefail

DEST=/opt/myosa-backend
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "== 1/5 menyalin berkas ke $DEST =="
mkdir -p "$DEST"
cp -f "$SRC"/main.py "$SRC"/engine.py "$SRC"/requirements.txt "$DEST"/

echo "== 2/5 menyiapkan python venv =="
if [ ! -d "$DEST/.venv" ]; then
  python3 -m venv "$DEST/.venv"
fi
"$DEST/.venv/bin/pip" install -q --upgrade pip
"$DEST/.venv/bin/pip" install -q -r "$DEST/requirements.txt"

echo "== 3/5 membuat unit systemd =="
cat > /etc/systemd/system/myosa-backend.service <<UNIT
[Unit]
Description=Myosa App Backend (FastAPI)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=$DEST
ExecStart=$DEST/.venv/bin/uvicorn main:app --host 127.0.0.1 --port 8787
Restart=always
RestartSec=3
User=root
Environment=PYTHONUNBUFFERED=1

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable --now myosa-backend >/dev/null 2>&1 || true
systemctl restart myosa-backend

echo "== 4/5 menunggu server siap =="
for i in $(seq 1 20); do
  if curl -s -m 3 http://127.0.0.1:8787/health >/dev/null 2>&1; then break; fi
  sleep 1
done

echo "== 5/5 hasil =="
curl -s -m 5 http://127.0.0.1:8787/health || true
echo
echo "Token backend kamu (salin ke aplikasi Android):"
cat "$HOME/.myosa-app/token.txt" 2>/dev/null || echo "(token dibuat saat server pertama kali jalan)"
echo
echo "Status: systemctl status myosa-backend"
echo "Log   : journalctl -u myosa-backend -n 50 --no-pager"
echo
echo "PENTING: backend hanya bind ke 127.0.0.1."
echo "Akses dari HP lewat salah satu cara:"
echo "  1) SSH tunnel dari HP (Termius): ssh -L 8787:127.0.0.1:8787 root@IP_VPS"
echo "  2) WireGuard / Tailscale, lalu akses IP privat VPS:8787"
echo "  3) Reverse proxy HTTPS (nginx + sertifikat) ke 127.0.0.1:8787"
