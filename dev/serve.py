"""Anteprima locale del solo ingresso J-Jolly in sviluppo."""
import json
import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

PAGE = Path(__file__).resolve().parents[1] / "iphone-finale.html"


class Preview(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.split("?", 1)[0] not in ("/", "/iphone-finale.html"):
            self.send_error(404)
            return
        key = os.getenv("JJ_LOCAL_PUBLISHABLE_KEY", "sb_publishable_NjmVJChB5cx9FZhW9Ktblg_sCtqf_iI")
        if key and (not key.startswith("sb_publishable_") or not all(
            c.isascii() and (c.isalnum() or c in "_-") for c in key
        )):
            self.send_error(500, "Invalid local publishable key")
            return
        config = json.dumps({"url": "http://127.0.0.1:54321" if os.getenv("JJ_LOCAL_PUBLISHABLE_KEY") else "https://uqglslbbnwwcdxqshton.supabase.co", "key": key})
        page = PAGE.read_text().replace("</head>", f"<script>window.JJ_STAGING={config}</script></head>", 1).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(page)))
        self.end_headers()
        self.wfile.write(page)


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 8765), Preview).serve_forever()
