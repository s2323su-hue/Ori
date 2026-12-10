"""Your own pictures as the clock's background.

Photos live in ~/.local/share/ori/wallpapers/. Add them from your phone (the page at
http://<clock>.local:8790/photos, see share.py) or copy them into that folder. Pick one,
or leave it on shuffle and Ori changes picture every few minutes.
"""
import logging
import random
import re
import shutil
import socket
import time
from pathlib import Path

from ..core.config import DATA_DIR

log = logging.getLogger("photos")
PHOTO_DIR = DATA_DIR / "wallpapers"
EXTS = (".jpg", ".jpeg", ".png", ".webp")
MAX_BYTES = 30 * 1024 * 1024


def kind_of(data):
    """The image type from its first bytes, or None. HEIC is reported so we can explain."""
    if data[:3] == b"\xff\xd8\xff":
        return "jpg"
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return "png"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "webp"
    if data[4:8] == b"ftyp" and data[8:12] in (b"heic", b"heix", b"mif1", b"msf1", b"hevc", b"avif"):
        return "heic"
    return None


def _lan_ip():
    """This Pi's address on the Wi-Fi (no packet is sent), as a fallback when .local is slow."""
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("10.255.255.255", 1))
        ip = s.getsockname()[0]
        s.close()
        return "" if ip.startswith("127.") else ip
    except OSError:
        return ""


class Photos:
    def __init__(self, cfg, bridge):
        self.cfg, self.bridge = cfg, bridge
        PHOTO_DIR.mkdir(parents=True, exist_ok=True)
        # The single photo from before (~/.local/share/ori/wallpaper.jpg) joins the collection.
        for ext in EXTS:
            old = DATA_DIR / f"wallpaper{ext}"
            if old.exists() and not (PHOTO_DIR / old.name).exists():
                shutil.copy2(old, PHOTO_DIR / old.name)
        code_file = DATA_DIR / "photo_code.txt"
        if not code_file.exists():
            code_file.write_text(f"{random.randint(0, 9999):04d}")
        self.code = code_file.read_text().strip()
        host = socket.gethostname() or "aiclock"
        port = int(cfg.get("port", 8790))
        self.address = f"{host}.local:{port}/photos"
        self.ip = _lan_ip()
        bridge.set("photoCode", self.code)
        bridge.set("photoAddress", self.address)
        bridge.set("shareIp", f"{self.ip}:{port}" if self.ip else "")
        self._shown = ""
        self.refresh()

    # ---------- the collection ----------
    def files(self):
        return sorted((p for p in PHOTO_DIR.iterdir() if p.suffix.lower() in EXTS and p.is_file()),
                      key=lambda p: p.stat().st_mtime, reverse=True)

    def _find(self, name):
        p = PHOTO_DIR / Path(str(name)).name          # never outside the folder
        return p if p.exists() and p.suffix.lower() in EXTS else None

    def refresh(self):
        """Re-read the folder and choose what's on screen."""
        files = self.files()
        self.bridge.set("wallpaperPhotos", [{"name": p.name, "url": p.as_uri()} for p in files])
        pick = self.bridge._photoPick
        if pick and not self._find(pick):
            self.bridge.set("photoPick", "")
            pick = ""
        current = self._find(pick) if pick else (self._find(self._shown) if self._shown else None)
        if current is None and files:
            current = files[0]
        self._show(current)

    def _show(self, path):
        self._shown = path.name if path else ""
        self.bridge.set("wallpaperPhoto", path.as_uri() if path else "")

    def pick(self, name=""):
        """Show one photo ("" or "shuffle" = change picture every few minutes)."""
        if name in ("", "shuffle"):
            self.bridge.set("photoPick", "")
            self.next()
            return "Shuffling your photos."
        p = self._find(name)
        if not p:
            return "I can't find that photo."
        self.bridge.set("photoPick", p.name)
        self._show(p)
        return ""

    def next(self):
        files = self.files()
        if not files:
            return self._show(None)
        others = [p for p in files if p.name != self._shown] or files
        self._show(random.choice(others))

    def rotate(self):
        """Called every few minutes: on shuffle, the next picture."""
        if not self.bridge._photoPick and len(self.files()) > 1:
            self.next()

    def delete(self, name):
        p = self._find(name)
        if not p:
            return "I can't find that photo."
        p.unlink()
        if self._shown == p.name:
            self._shown = ""
        self.refresh()
        return "Photo removed."

    # ---------- from the phone page (runs on the server thread) ----------
    def save(self, filename, data):
        """Returns (ok, message). The bridge refresh is done by the caller on the UI thread."""
        if len(data) > MAX_BYTES:
            return False, "That picture is too big (30 MB at most)."
        kind = kind_of(data)
        if kind == "heic":
            return False, "That's an iPhone HEIC photo. Share it as JPEG (Settings › Camera › Formats › Most Compatible) and try again."
        if not kind:
            return False, "That isn't a JPEG, PNG or WebP picture."
        stem = re.sub(r"[^A-Za-z0-9_-]+", "-", Path(filename or "photo").stem).strip("-")[:40] or "photo"
        name = f"{stem}-{int(time.time() * 1000) % 10**9}.{kind}"
        tmp = PHOTO_DIR / (name + ".part")
        tmp.write_bytes(data)
        tmp.rename(PHOTO_DIR / name)
        log.info("photo added: %s (%d KB)", name, len(data) // 1024)
        return True, name
