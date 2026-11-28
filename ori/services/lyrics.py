"""Synced lyrics from LRCLIB, cached on disk so repeats are instant/offline."""
import hashlib
import json
import logging
import re
import threading
import urllib.error
import urllib.parse
import urllib.request

from PySide6.QtCore import QObject, Signal

from ..core.config import CACHE_DIR

log = logging.getLogger("lyrics")
LINE = re.compile(r"\[(\d+):(\d+(?:\.\d+)?)\]")
UA = "Ori/2.0 (Softline Studios smart speaker)"


def parse_lrc(text):
    lines = []
    for raw in (text or "").splitlines():
        stamps = LINE.findall(raw)
        words = LINE.sub("", raw).strip()
        for minutes, seconds in stamps:
            lines.append({"t": int((int(minutes) * 60 + float(seconds)) * 1000), "text": words})
    lines.sort(key=lambda l: l["t"])
    return lines


class LyricsService(QObject):
    # track_id, lines [{t, text}], status: "ok" | "plain" | "none" | "loading"
    ready = Signal(str, list, str)

    def __init__(self, net):
        super().__init__()
        self.net = net
        self.folder = CACHE_DIR / "lyrics"
        self.folder.mkdir(parents=True, exist_ok=True)
        self._current = ""
        self._lock = threading.Lock()

    def request(self, track):
        key = track.get("track_id") or f"{track.get('title')}|{track.get('artist')}"
        if not track.get("title") or key == self._current:
            return
        self._current = key
        self.ready.emit(key, [], "loading")
        threading.Thread(target=self._fetch, args=(key, dict(track)), daemon=True).start()

    def _cache_file(self, key):
        return self.folder / (hashlib.sha1(key.encode()).hexdigest()[:20] + ".json")

    def _fetch(self, key, track):
        path = self._cache_file(key)
        try:
            if path.exists():
                data = json.loads(path.read_text())
            else:
                if not self.net.online:
                    self.ready.emit(key, [], "none")
                    return
                data = self._lookup(track)
                path.write_text(json.dumps(data))
        except Exception as exc:
            log.warning("lyrics lookup failed: %s", exc)
            data = {}

        if key != self._current:
            return  # song already changed
        if data.get("syncedLyrics"):
            self.ready.emit(key, parse_lrc(data["syncedLyrics"]), "ok")
        elif data.get("instrumental"):
            self.ready.emit(key, [], "instrumental")
        elif data.get("plainLyrics"):
            lines = [{"t": -1, "text": l} for l in data["plainLyrics"].splitlines() if l.strip()]
            self.ready.emit(key, lines, "plain")
        else:
            self.ready.emit(key, [], "none")

    def _get(self, url):
        req = urllib.request.Request(url, headers={"User-Agent": UA})
        try:
            with urllib.request.urlopen(req, timeout=8) as resp:
                return json.loads(resp.read())
        except urllib.error.HTTPError as exc:
            if exc.code == 404:
                return None
            raise

    def _lookup(self, track):
        title = re.sub(r"\s*[\(\[].*?(remaster|version|edit|mono|stereo).*?[\)\]]", "", track["title"], flags=re.I)
        title = title.split(" - ")[0].strip()
        artist = track.get("artist", "").split(",")[0].strip()
        q = {"track_name": title, "artist_name": artist}
        if track.get("album"):
            q["album_name"] = track["album"]
        if track.get("duration_ms"):
            q["duration"] = round(track["duration_ms"] / 1000)
        hit = self._get("https://lrclib.net/api/get?" + urllib.parse.urlencode(q))
        if hit:
            return hit
        # Fuzzy fallback: search and take the closest duration with synced lyrics.
        results = self._get("https://lrclib.net/api/search?" + urllib.parse.urlencode(
            {"track_name": title, "artist_name": artist})) or []
        target = (track.get("duration_ms") or 0) / 1000
        synced = [r for r in results if r.get("syncedLyrics")] or results
        if not synced:
            return {}
        return min(synced, key=lambda r: abs((r.get("duration") or 0) - target))
