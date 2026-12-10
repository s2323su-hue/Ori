"""Share the Focus timer and today's garden on the local network.

For the Art Matrix "Ori Garden" plugin (and anything else on your Wi-Fi):

  GET  /focus           -> {"focus": {...}, "garden": {...}, "dark": bool, "night": bool}
  POST /focus/toggle    start or pause a round      (also: start, pause, stop)

And your background photos, from a phone on the same Wi-Fi (needs the 4-digit code
shown on the clock: long-press the clock › Background):

  GET  /photos                 the upload page
  GET  /photos/list            your photos           (header X-Ori-Code)
  GET  /photos/file/<name>     one photo, for the page's thumbnails (?code=)
  POST /photos/upload          one picture as the body, X-Filename header
  POST /photos/delete/<name>

And the wardrobe (same code), for adding clothes from a phone:

  GET  /wardrobe               the page (cutout happens in the phone's browser)
  GET  /wardrobe/info          {"ai": bool}
  GET  /wardrobe/list          your pieces
  GET  /wardrobe/file/<name>   a piece's photo (?code=)
  POST /wardrobe/item          {name, cat, color, photo (data URL), cut, f, season, tags}
  POST /wardrobe/delete        {id}
  POST /wardrobe/scan          {image: base64 JPEG} -> the AI's name and category

Turn it all off with [share] enabled = false in ori.toml.
"""
import datetime as dt
import json
import logging
import threading
import socket
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

log = logging.getLogger("share")
ACTIONS = ("toggle", "start", "pause", "stop")


class _DualStackServer(ThreadingHTTPServer):
    address_family = socket.AF_INET6

    def server_bind(self):
        try:
            self.socket.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0)
        except (OSError, AttributeError):
            pass
        self.socket.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.socket.bind(self.server_address)
        self.server_name, self.server_port = "ori", self.server_address[1]   # no slow reverse lookup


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
    def __init__(self, cfg, bridge, photos=None, wardrobe=None):
        self.cfg, self.bridge, self.photos, self.wardrobe = cfg, bridge, photos, wardrobe
        if not cfg.get("enabled", True):
            return
        port = int(cfg.get("port", 8790))
        share = self

        class Handler(BaseHTTPRequestHandler):
            server_version = "Ori"

            def handle(self):
                # Phone browsers try https:// first when the address is typed without http://.
                # This server is plain http: close those at once, so the browser falls back
                # to http straight away instead of waiting for a timeout.
                try:
                    first = self.connection.recv(1, socket.MSG_PEEK)
                except OSError:
                    return
                if not first or first == b"\x16":
                    return
                super().handle()

            def _json(self, code, data):
                body = json.dumps(data).encode()
                self.send_response(code)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                self.send_header("Access-Control-Allow-Origin", "*")
                self.send_header("Connection", "close")
                self.end_headers()
                self.wfile.write(body)

            def _code_ok(self):
                q = urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query)
                given = self.headers.get("X-Ori-Code") or (q.get("code") or [""])[0]
                return share.photos is not None and given.strip() == share.photos.code

            def do_GET(self):
                path = urllib.parse.unquote(self.path.split("?")[0]).rstrip("/")
                if path == "/focus":
                    self._json(200, focus_state(share.bridge))
                elif path == "/photos" and share.photos is not None:
                    body = PHOTOS_PAGE.encode()
                    self.send_response(200)
                    self.send_header("Content-Type", "text/html; charset=utf-8")
                    self.send_header("Content-Length", str(len(body)))
                    self.end_headers()
                    self.wfile.write(body)
                elif path == "/wardrobe" and share.wardrobe is not None:
                    from pathlib import Path
                    body = (Path(__file__).resolve().parent.parent / "web" / "wardrobe.html").read_bytes()
                    self.send_response(200)
                    self.send_header("Content-Type", "text/html; charset=utf-8")
                    self.send_header("Content-Length", str(len(body)))
                    self.end_headers()
                    self.wfile.write(body)
                elif path == "/wardrobe/info" and share.wardrobe is not None:
                    if not self._code_ok():
                        return self._json(403, {"error": "That code isn't right."})
                    cut = share.wardrobe.cutter
                    if cut is not None:
                        cut.warm()            # get the model ready while you pick a photo
                    self._json(200, {"ai": share.wardrobe.ai is not None, "count": len(share.wardrobe.items),
                                     "cutout": bool(cut is not None and cut.available)})
                elif path == "/wardrobe/list" and share.wardrobe is not None:
                    if not self._code_ok():
                        return self._json(403, {"error": "That code isn't right."})
                    code = urllib.parse.quote(share.photos.code)
                    self._json(200, {"items": [
                        {"id": i["id"], "name": i["name"], "cat": i["cat"], "color": i.get("color"), "cut": bool(i.get("cut")),
                         "photo": f"/wardrobe/file/{urllib.parse.quote(i['photo'])}?code={code}" if i.get("photo") else "",
                         "side": f"/wardrobe/file/{urllib.parse.quote(i['side'])}?code={code}" if i.get("side") else ""}
                        for i in share.wardrobe.items]})
                elif path.startswith("/wardrobe/file/") and share.wardrobe is not None:
                    if not self._code_ok():
                        return self._json(403, {"error": "That code isn't right."})
                    f = share.wardrobe.photo_path(path.rsplit("/", 1)[-1])
                    if not f:
                        return self._json(404, {"error": "not found"})
                    data = f.read_bytes()
                    self.send_response(200)
                    self.send_header("Content-Type", {"png": "image/png", "webp": "image/webp", "svg": "image/svg+xml"}
                                     .get(f.suffix[1:].lower(), "image/jpeg"))
                    self.send_header("Content-Length", str(len(data)))
                    self.send_header("Cache-Control", "max-age=86400")
                    self.end_headers()
                    self.wfile.write(data)
                elif path == "/photos/list":
                    if not self._code_ok():
                        return self._json(403, {"error": "That code isn't right."})
                    pick = share.bridge._photoPick
                    self._json(200, {"photos": [{"name": p.name, "picked": p.name == pick}
                                                for p in share.photos.files()]})
                elif path.startswith("/photos/file/"):
                    if not self._code_ok():
                        return self._json(403, {"error": "That code isn't right."})
                    f = share.photos._find(path.rsplit("/", 1)[-1])
                    if not f:
                        return self._json(404, {"error": "not found"})
                    data = f.read_bytes()
                    self.send_response(200)
                    self.send_header("Content-Type", {"png": "image/png", "webp": "image/webp"}.get(f.suffix[1:].lower(), "image/jpeg"))
                    self.send_header("Content-Length", str(len(data)))
                    self.send_header("Cache-Control", "max-age=86400")
                    self.end_headers()
                    self.wfile.write(data)
                else:
                    self._json(404, {"error": "not found"})

            def _photos_post(self, parts, length):
                from .photos import MAX_BYTES
                if not self._code_ok():
                    if length:
                        self.rfile.read(min(length, MAX_BYTES))
                    return self._json(403, {"error": "That code isn't right."})
                if parts[1] == "upload":
                    if length <= 0 or length > MAX_BYTES:
                        return self._json(413, {"error": "That picture is too big (30 MB at most)."})
                    data = self.rfile.read(length)
                    name = urllib.parse.unquote(self.headers.get("X-Filename") or "photo.jpg")
                    ok, msg = share.photos.save(name, data)
                    if not ok:
                        return self._json(415, {"error": msg})
                    share.bridge.call_in_ui(share.photos.refresh)
                    return self._json(200, {"ok": True, "name": msg})
                if length:
                    self.rfile.read(min(length, 4096))
                if parts[1] == "delete" and len(parts) == 3:
                    return self._json(200, {"say": share.bridge.call_in_ui(lambda: share.photos.delete(parts[2]))})
                if parts[1] == "pick" and len(parts) >= 2:
                    name = parts[2] if len(parts) == 3 else ""
                    def pick():
                        share.bridge.dispatcher.dispatch("ui.wallpaper", {"mode": "photo"})
                        return share.photos.pick(name)
                    return self._json(200, {"say": share.bridge.call_in_ui(pick)})
                return self._json(404, {"error": "not found"})

            def _wardrobe_post(self, action, length):
                if length > 8 * 1024 * 1024:
                    return self._json(413, {"error": "That's too big."})
                body = self.rfile.read(length) if length else b""
                if not self._code_ok():
                    return self._json(403, {"error": "That code isn't right."})
                if action == "cutout":            # the photo itself is the body; the answer is a mask PNG
                    cut = share.wardrobe.cutter
                    try:
                        png = cut.mask(body) if cut is not None else None
                    except Exception as exc:
                        log.warning("AI cutout failed: %s", exc)
                        png = None
                    if not png:
                        return self._json(503, {"error": "AI cutout isn't available."})
                    self.send_response(200)
                    self.send_header("Content-Type", "image/png")
                    self.send_header("Content-Length", str(len(png)))
                    self.end_headers()
                    self.wfile.write(png)
                    return
                try:
                    data = json.loads(body or b"{}")
                except ValueError:
                    return self._json(400, {"error": "bad request"})
                w = share.wardrobe
                if action == "item":
                    ok, msg = w.add_item(data)
                    return self._json(200 if ok else 400, {"ok": True, "id": msg} if ok else {"error": msg})
                if action == "delete":
                    return self._json(200, {"ok": True, "say": w.delete(str(data.get("id") or ""))})
                if action == "side":
                    ok, msg = w.set_side(str(data.get("id") or ""), data.get("photo"), bool(data.get("cut")))
                    return self._json(200 if ok else 400, {"ok": True} if ok else {"error": msg})
                if action == "scan":
                    return self._json(200, w.scan(str(data.get("image") or "")))
                return self._json(404, {"error": "not found"})

            def do_POST(self):
                length = int(self.headers.get("Content-Length") or 0)
                parts = [urllib.parse.unquote(p) for p in self.path.split("?")[0].strip("/").split("/")]
                if parts and parts[0] == "photos" and len(parts) >= 2:
                    return self._photos_post(parts, length)
                if len(parts) == 2 and parts[0] == "wardrobe" and share.wardrobe is not None:
                    return self._wardrobe_post(parts[1], length)
                if length:
                    self.rfile.read(min(length, 4096))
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
            # IPv6 and IPv4 together: phones resolve aiclock.local to the Pi's IPv6 address first,
            # and an IPv4-only server made every request wait for that to time out (slow page).
            self.httpd = _DualStackServer(("::", port), Handler)
        except OSError:
            try:
                self.httpd = ThreadingHTTPServer(("0.0.0.0", port), Handler)
            except OSError as exc:
                log.warning("sharing off: port %d unavailable (%s)", port, exc)
                return
        self.httpd.daemon_threads = True
        threading.Thread(target=self.httpd.serve_forever, name="share", daemon=True).start()
        log.info("sharing the Focus garden on port %d", port)


PHOTOS_PAGE = """<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>Ori · Background photos</title>
<style>
  :root { color-scheme: light dark; --bg:#f4f2ee; --card:#fff; --ink:#17161c; --muted:#6b6975; --accent:#1d7fe6; --line:rgba(0,0,0,.08) }
  @media (prefers-color-scheme: dark) { :root { --bg:#0d0d10; --card:#1c1c21; --ink:#f5f5f7; --muted:#a1a1aa; --line:rgba(255,255,255,.1) } }
  * { box-sizing: border-box; -webkit-tap-highlight-color: transparent }
  body { margin:0; font:16px/1.4 -apple-system, system-ui, "Segoe UI", sans-serif; background:var(--bg); color:var(--ink);
         padding: max(20px, env(safe-area-inset-top)) 18px 40px }
  h1 { font-size: 30px; margin: 6px 0 2px; letter-spacing: -.5px }
  p.sub { color: var(--muted); margin: 0 0 20px }
  .card { background: var(--card); border-radius: 22px; padding: 18px; margin-bottom: 16px; box-shadow: 0 6px 24px rgba(0,0,0,.06) }
  label { font-size: 13px; font-weight: 700; letter-spacing: 1px; color: var(--muted) }
  input[type=text] { width: 100%; font-size: 28px; letter-spacing: 10px; text-align: center; padding: 12px; margin-top: 8px;
         border-radius: 14px; border: 1px solid var(--line); background: transparent; color: var(--ink) }
  .btn { display:block; width:100%; text-align:center; padding:16px; border-radius:16px; border:0; font-size:18px; font-weight:700;
         background: var(--accent); color: #fff }
  .btn.ghost { background: transparent; color: var(--accent); border: 1.5px solid var(--accent); margin-top: 10px }
  #status { min-height: 22px; margin-top: 12px; color: var(--muted); text-align: center }
  .grid { display:grid; grid-template-columns: repeat(auto-fill, minmax(140px, 1fr)); gap: 12px }
  .ph { position: relative; aspect-ratio: 16/10; border-radius: 14px; overflow: hidden; background: var(--line) }
  .ph img { width:100%; height:100%; object-fit: cover; display:block }
  .ph.picked { outline: 3px solid var(--accent); outline-offset: 2px }
  .ph .x { position:absolute; top:6px; right:6px; width:30px; height:30px; border-radius:15px; border:0; font-size:18px;
           background: rgba(0,0,0,.55); color:#fff }
  .ph .use { position:absolute; left:6px; bottom:6px; padding:5px 10px; border-radius:12px; border:0; font-size:13px; font-weight:700;
           background: rgba(255,255,255,.85); color:#17161c }
  .hidden { display: none }
</style></head><body>
<h1>Background photos</h1>
<p class="sub">Pictures for Ori's clock. They show in the Liquid Glass theme.</p>

<div class="card" id="codeCard">
  <label>CODE ON THE CLOCK</label>
  <input id="code" type="text" inputmode="numeric" maxlength="4" placeholder="0000" autocomplete="off">
  <div style="color:var(--muted);font-size:14px;margin-top:8px">Long-press the clock › Background shows it.</div>
</div>

<div class="card hidden" id="addCard">
  <input id="files" type="file" accept="image/*" multiple class="hidden">
  <button class="btn" id="pickBtn">Add photos</button>
  <button class="btn ghost" id="shuffleBtn">Shuffle on the clock</button>
  <div id="status"></div>
</div>

<div class="grid" id="grid"></div>

<script>
const $ = id => document.getElementById(id);
let code = localStorage.getItem("oriCode") || "";
$("code").value = code;
const say = t => $("status").textContent = t;
async function api(path, opts = {}) {
  opts.headers = Object.assign({ "X-Ori-Code": code }, opts.headers || {});
  const r = await fetch(path, opts);
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(j.error || ("Error " + r.status));
  return j;
}
async function load() {
  try {
    const j = await api("/photos/list");
    localStorage.setItem("oriCode", code);
    $("addCard").classList.remove("hidden");
    $("codeCard").classList.add("hidden");
    const g = $("grid"); g.innerHTML = "";
    for (const p of j.photos) {
      const d = document.createElement("div"); d.className = "ph" + (p.picked ? " picked" : "");
      const img = document.createElement("img"); img.loading = "lazy";
      img.src = "/photos/file/" + encodeURIComponent(p.name) + "?code=" + code; d.appendChild(img);
      const x = document.createElement("button"); x.className = "x"; x.textContent = "×";
      x.onclick = async () => { if (confirm("Remove this photo from the clock?")) { await api("/photos/delete/" + encodeURIComponent(p.name), { method: "POST" }); load() } };
      const u = document.createElement("button"); u.className = "use"; u.textContent = p.picked ? "On the clock" : "Use this";
      u.onclick = async () => { await api("/photos/pick/" + encodeURIComponent(p.name), { method: "POST" }); load() };
      d.appendChild(x); d.appendChild(u); g.appendChild(d);
    }
    if (!j.photos.length) say("No photos yet. Add some!");
  } catch (e) {
    $("codeCard").classList.remove("hidden"); $("addCard").classList.add("hidden");
    if (code) say(e.message);
  }
}
$("code").addEventListener("input", e => { code = e.target.value.replace(/\\D/g, ""); if (code.length === 4) load() });
$("pickBtn").onclick = () => $("files").click();
$("shuffleBtn").onclick = async () => { await api("/photos/pick", { method: "POST" }); say("Shuffling your photos."); load() };
$("files").onchange = async e => {
  const files = [...e.target.files]; let done = 0, failed = [];
  for (const f of files) {
    say("Sending " + (done + 1) + " of " + files.length + "…");
    try { await api("/photos/upload", { method: "POST", body: f, headers: { "X-Filename": encodeURIComponent(f.name) } }); done++ }
    catch (err) { failed.push(err.message) }
  }
  e.target.value = "";
  say(done + " photo" + (done === 1 ? "" : "s") + " added." + (failed.length ? " " + failed[0] : ""));
  load();
};
if (code.length === 4) load();
</script></body></html>
"""
