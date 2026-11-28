"""Spotify: account-wide playback through the Web API, Soloist ("AI Clock")
as the local speaker.

Fixes over the old version:
- polls every ~4 s (1 s right after a command) instead of every 500 ms; the
  UI interpolates the progress bar between polls, so it still moves smoothly
- honours Retry-After on 429 and backs off on errors (old log: 265 x 429)
- waits for the network instead of hammering DNS (old log: 587 DNS failures)
- all calls happen on one worker thread, never the UI thread
"""
import json
import logging
import queue
import subprocess
import threading
import time

from PySide6.QtCore import QObject, Signal

from ..core.config import read_env_file
from ..core.log import RepeatFilter

log = logging.getLogger("spotify")
EMPTY = {"active": False, "playing": False, "title": "", "artist": "", "album": "",
         "artwork": "", "progress_ms": 0, "duration_ms": 0, "device": "", "track_id": "",
         "stamp": 0.0}


class SpotifyService(QObject):
    changed = Signal(dict)
    status = Signal(str)          # "", "offline", "needs_signin", "rate_limited"

    def __init__(self, cfg, net):
        super().__init__()
        self.cfg = cfg
        self.net = net
        self.state = dict(EMPTY)
        self._client = None
        self._jobs = queue.Queue()
        self._wake = threading.Event()
        self._fast_until = 0.0
        self._backoff_until = 0.0
        self._paused_by_voice = False
        self._repeat = RepeatFilter(log)
        threading.Thread(target=self._run, name="spotify", daemon=True).start()

    # ---------- public (any thread) ----------
    def play_pause(self):
        self._queue("pause" if self.state.get("playing") else "play")
        return "Paused." if self.state.get("playing") else "Playing."

    def play(self):
        self._queue("play"); return "Playing."

    def pause(self):
        self._queue("pause"); return "Paused."

    def next(self):
        self._queue("next"); return "Skipping."

    def previous(self):
        self._queue("prev"); return "Going back."

    def seek(self, ms):
        self._queue("seek", int(ms))

    def duck_for_voice(self):
        """Pause while Ori listens/talks; resume() undoes it only if we paused."""
        if self.state.get("playing"):
            self._paused_by_voice = True
            self._queue("pause")

    def resume_after_voice(self):
        if self._paused_by_voice:
            self._paused_by_voice = False
            self._queue("play")

    def search_and_play(self, query):
        self._queue("search", query)
        return f"Playing {query}."

    def describe(self):
        s = self.state
        if not s["active"] or not s["title"]:
            return "Nothing is playing right now."
        return f"That's {s['title']} by {s['artist']}."

    # ---------- worker ----------
    def _queue(self, action, arg=None):
        # Optimistic UI: flip play state immediately.
        if action in ("play", "pause"):
            self._apply({**self.state, "playing": action == "play"}, keep_stamp=False)
        self._jobs.put((action, arg))
        self._wake.set()

    def _client_or_none(self):
        if self._client is not None:
            return self._client
        env = read_env_file(self.cfg["env_file"])
        if not env.get("SPOTIFY_CLIENT_ID"):
            self.status.emit("needs_signin")
            return None
        import spotipy
        from spotipy.oauth2 import SpotifyOAuth
        auth = SpotifyOAuth(
            client_id=env["SPOTIFY_CLIENT_ID"],
            client_secret=env.get("SPOTIFY_CLIENT_SECRET", ""),
            redirect_uri=env.get("SPOTIFY_REDIRECT_URI", "http://127.0.0.1:8888/callback"),
            scope="user-read-playback-state user-read-currently-playing user-modify-playback-state",
            cache_path=self.cfg["cache_file"],
            open_browser=False,
        )
        self._client = spotipy.Spotify(auth_manager=auth, requests_timeout=6, retries=0)
        return self._client

    def _run(self):
        while True:
            interval = 1.0 if time.monotonic() < self._fast_until else float(self.cfg["poll_seconds"])
            if not self.state.get("playing"):
                interval = max(interval, 6.0) if time.monotonic() >= self._fast_until else interval
            self._wake.wait(interval)
            self._wake.clear()

            if not self.net.online:
                self.status.emit("offline")
                self.net.wait_online(30)
                continue
            wait = self._backoff_until - time.monotonic()
            if wait > 0:
                time.sleep(min(wait, 30))
                continue

            try:
                while not self._jobs.empty():
                    action, arg = self._jobs.get_nowait()
                    self._do(action, arg)
                    self._fast_until = time.monotonic() + 5
                self._poll()
                self.status.emit("")
                self._repeat.clear("poll")
            except Exception as exc:
                self._handle_error(exc)

    def _handle_error(self, exc):
        code = getattr(exc, "http_status", None)
        if code == 429:
            retry = 30
            headers = getattr(exc, "headers", None) or {}
            try:
                retry = int(headers.get("Retry-After", retry))
            except (TypeError, ValueError):
                pass
            self._backoff_until = time.monotonic() + max(5, retry)
            self.status.emit("rate_limited")
            self._repeat.warn("429", f"rate limited, waiting {retry}s")
        elif code == 401:
            self._client = None
            self._backoff_until = time.monotonic() + 60
            self.status.emit("needs_signin")
            self._repeat.warn("401", "token rejected; run tools/spotify_signin.py if this persists")
        else:
            self._backoff_until = time.monotonic() + 10
            self._repeat.warn("poll", f"spotify error: {exc}")

    def _poll(self):
        sp = self._client_or_none()
        if sp is None:
            return
        data = sp.current_playback(additional_types="episode")
        if not data or not data.get("item"):
            self._apply(dict(EMPTY))
            return
        item = data["item"]
        album = item.get("album") or {}
        images = album.get("images") or item.get("images") or []
        artists = item.get("artists") or []
        device = data.get("device") or {}
        self._apply({
            "active": True,
            "playing": bool(data.get("is_playing")),
            "title": item.get("name") or "",
            "artist": ", ".join(a.get("name", "") for a in artists) or (item.get("show") or {}).get("name", ""),
            "album": album.get("name") or "",
            "artwork": images[0]["url"] if images else "",
            "progress_ms": int(data.get("progress_ms") or 0),
            "duration_ms": int(item.get("duration_ms") or 0),
            "device": device.get("name") or "",
            "track_id": item.get("id") or "",
            "volume": (device.get("volume_percent")),
        })

    def _apply(self, new, keep_stamp=True):
        new["stamp"] = time.time()  # QML interpolates progress from this moment
        if not keep_stamp:
            # play/pause toggle: re-anchor progress at the interpolated position
            old = self.state
            if old.get("playing"):
                new["progress_ms"] = min(old["duration_ms"], old["progress_ms"] + int((time.time() - old["stamp"]) * 1000))
        self.state = new
        self.changed.emit(dict(new))

    def _is_local(self):
        return (self.state.get("device") or "").casefold() == self.cfg["local_device"].casefold()

    def _do(self, action, arg):
        sp = self._client_or_none()
        api = {
            "play": lambda: sp.start_playback(),
            "pause": lambda: sp.pause_playback(),
            "next": lambda: sp.next_track(),
            "prev": lambda: sp.previous_track(),
            "seek": lambda: sp.seek_track(arg),
        }
        if action == "search" and sp is not None:
            res = sp.search(q=arg, type="track,playlist", limit=1)
            tracks = (res.get("tracks") or {}).get("items") or []
            lists = (res.get("playlists") or {}).get("items") or []
            lists = [p for p in lists if p]
            if tracks:
                sp.start_playback(uris=[tracks[0]["uri"]])
            elif lists:
                sp.start_playback(context_uri=lists[0]["uri"])
            return
        try:
            if sp is None:
                raise RuntimeError("no Spotify client")
            api[action]()
        except Exception as exc:
            if getattr(exc, "http_status", None) == 429:
                raise
            # Web API refused (no active device, etc.) -> ask Soloist directly.
            local = {"play": "play", "pause": "pause", "next": "next", "prev": "prev"}.get(action)
            if not local:
                raise
            log.info("web API %s failed (%s); using Soloist", action, exc)
            self._soloist(local)

    def _soloist(self, *args):
        cmd = [self.cfg["soloist_bin"], "ctl", "-w", self.cfg["soloist_ws"], *args]
        result = subprocess.run(cmd, capture_output=True, text=True, timeout=6, check=False)
        if result.returncode:
            msg = (result.stderr or result.stdout).strip()
            if "not logged in" in msg:
                self.status.emit("soloist_signin")
            raise RuntimeError("Soloist: " + (msg or "failed"))
        return result.stdout
