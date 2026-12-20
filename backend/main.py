"""
main.py - titik masuk backend Myosa App (uvicorn).

Logika aplikasi ada di server.py supaya bisa diimpor tes (uji_*.py) tanpa
menjalankan server. Jalankan:
    uvicorn main:app --host 127.0.0.1 --port 8787
atau langsung:
    uvicorn server:app --host 127.0.0.1 --port 8787
"""
from server import app  # noqa: F401  (uvicorn mencari `app`)

__all__ = ["app"]
