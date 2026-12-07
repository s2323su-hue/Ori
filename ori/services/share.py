"""Share the Focus timer and today's garden on the local network.

For the Art Matrix "Ori Garden" plugin (and anything else on your Wi-Fi):

  GET  /focus           -> {"focus": {...}, "garden": {...}, "dark": bool, "night": bool}
  POST /focus/toggle    start or pause a round      (also: start, pause, stop)

Only the Focus timer and garden are shared, and only those four actions are
accepted. Turn it off with [share] enabled = false in ori.toml.
"""
import datetime as dt
import json
import logging
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

log = logging.getLogger("share")
ACTIONS = ("toggle", "start", "pause", "stop")


def focus_state(bridge):
    f = dict(bridge._focus or {})
    g = dict(bridge._garden or {})
    now_ms = time.time() * 1000
    running = bool(f.get("running"))
    total = int(f.get("totalMs") or 25 * 60000)
    left = max(0, int(float(f.get("endsAt") or 0) - now_ms)) if running else int(f.get("leftMs") or total)
    today = dt.date.today().isoformat()
    trees = [int(t) for t in g.get("trees", [])] if g.get("date") == today else []
    return {
        "focus": {"known": bool(f), "mode": f.get("mode", "focus"), "running": running,
                  "left_ms": left, "total_ms": total, "seed": int(f.get("seed") or 1)},
        "garden": {"trees": trees, "minutes": int(g.get("minutes", 0)) if trees else 0},
        "dark": bool(bridge._dark),
        "night": bool(bridge._night),
    }


class ShareServer:
    def __init__(self, cfg, bridge):
        self.cfg, self.bridge = cfg, bridge
        if not cfg.get("enabled", True):
            return
        port = int(cfg.get("port", 8790))
        share = self

        class Handler(BaseHTTPRequestHandler):
            server_version = "Ori"

            def _json(self, code, data):
                body = json.dumps(data).encode()
                self.send_response(code)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                self.send_header("Access-Control-Allow-Origin", "*")
                self.send_header("Connection", "close")
                self.end_headers()
                self.wfile.write(body)

            def do_GET(self):
                if self.path.split("?")[0].rstrip("/") == "/focus":
                    self._json(200, focus_state(share.bridge))
                else:
                    self._json(404, {"error": "not found"})

            def do_POST(self):
                length = int(self.headers.get("Content-Length") or 0)
                if length:
                    self.rfile.read(min(length, 4096))
                parts = self.path.split("?")[0].strip("/").split("/")
                if len(parts) == 2 and parts[0] == "focus" and parts[1] in ACTIONS:
                    action = parts[1]
                    share.bridge.focusCommand.emit(action)   # queued onto the UI thread
                    time.sleep(0.25)                           # let the Focus page update first
                    self._json(200, focus_state(share.bridge))
                else:
                    self._json(404, {"error": "not found"})

            def log_message(self, fmt, *args):
                pass

        try:
            self.httpd = ThreadingHTTPServer(("0.0.0.0", port), Handler)
            self.httpd.daemon_threads = True
        except OSError as exc:
            log.warning("sharing off: port %d unavailable (%s)", port, exc)
            return
        threading.Thread(target=self.httpd.serve_forever, name="share", daemon=True).start()
        log.info("sharing the Focus garden on port %d", port)
