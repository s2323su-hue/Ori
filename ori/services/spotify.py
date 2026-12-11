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
SCOPES_BASIC = "user-read-playback-state user-read-currently-playing user-modify-playback-state"
SCOPES_FULL = SCOPES_BASIC + (" playlist-read-private playlist-read-collaborative user-library-read"
                              " user-read-recently-played user-top-read")

EMPTY = {"active": False, "playing": False, "title": "", "artist": "", "album": "",
         "artwork": "", "progress_ms": 0, "duration_ms": 0, "device": "", "track_id": "",
         "stamp": 0.0}


class SpotifyService(QObject):
    changed = Signal(dict)
    djChanged = Signal(bool)       # Jarvis DJ mode on/off (for the Music page button)
    browsed = Signal(str, dict)   # view ("home", "search", "playlists", "liked", "detail"), data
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
        self.can_browse = False
        self._device_id = None
        self.dj = {"on": False, "tracks": [], "mood": "", "misses": 0, "extending": False}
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

    def play_request(self, query="", kind="", shuffle=None):
        """Voice: "play my chill playlist", "play songs by Laufey", "play my liked songs".

        kind: "" (guess), "song", "artist", "album", "playlist", "liked".
        Looks in your own playlists first, then searches Spotify. Returns what Ori says.
        """
        query, kind = (query or "").strip(), (kind or "").strip().lower()
        self._dj_on(False)               # you picked something: Jarvis stops DJing
        sp = self._client_or_none()
        if sp is None:
            return "Spotify isn't signed in yet."
        try:
            found = self._find(sp, query, kind)
        except Exception as exc:
            log.warning("play_request %r failed: %s", query, exc)
            return "Sorry, I couldn't reach Spotify."
        if not found and kind == "liked":
            self._queue("play")      # no library access yet: just carry on playing
            return "Playing."
        if not found:
            return f"I couldn't find {query} on Spotify." if query else "I couldn't find that."
        say, job = found
        import re
        say = re.sub(r"[^\w\s'&,.!?-]", "", say).replace("  ", " ")   # no emoji in Ori's voice
        if shuffle is not None:
            self._jobs.put(("shuffle", bool(shuffle)))
        self._jobs.put(("play_uri", job))
        self._fast_until = time.monotonic() + 8
        self._wake.set()
        return say

    def _find(self, sp, query, kind):
        import difflib
        import random
        q = query.casefold()
        job = lambda uri="", context="", uris=None: {"uri": uri, "context_uri": context, "uris": uris or []}
        if self.can_browse and (kind == "liked" or q in ("liked songs", "my liked songs", "favourites",
                                                          "my favourites", "my favorites", "favorites", "my songs")):
            items = (sp.current_user_saved_tracks(limit=50) or {}).get("items", [])
            uris = [i["track"]["uri"] for i in items if i.get("track")]
            if uris:
                random.shuffle(uris)
                return "Playing your liked songs.", job(uris=uris)
        # Your own and followed playlists, matched by name ("chill" finds "chill vibes 🌙").
        if self.can_browse and q and kind in ("", "playlist"):
            mine, offset = [], 0
            while offset < 200:
                page = sp.current_user_playlists(limit=50, offset=offset) or {}
                mine += [p for p in page.get("items", []) if p]
                if not page.get("next"):
                    break
                offset += 50
            def score(p):
                name = (p.get("name") or "").casefold()
                return 1.0 if q == name else 0.92 if q in name.split() or (len(q) > 3 and q in name) \
                    else difflib.SequenceMatcher(None, q, name).ratio()
            best = max(mine, key=score, default=None)
            if best and score(best) >= (0.6 if kind == "playlist" else 0.85):
                return f"Playing your {best['name']} playlist.", job(context=best["uri"])
        if not q:
            return None
        types = {"song": "track", "artist": "artist", "album": "album", "playlist": "playlist"}.get(kind, "track,artist,playlist")
        res = sp.search(q=query, type=types, limit=5)
        first = lambda t: next((i for i in (res.get(t + "s") or {}).get("items") or [] if i), None)
        artist, track, album, plist = first("artist"), first("track"), first("album"), first("playlist")
        if kind == "artist" and artist:
            return f"Playing {artist['name']}.", job(context=artist["uri"])
        if kind == "album" and album:
            return f"Playing {album['name']} by {album['artists'][0]['name']}.", job(context=album["uri"])
        if kind == "playlist" and plist:
            return f"Playing the {plist['name']} playlist.", job(context=plist["uri"])
        if kind == "" and artist and difflib.SequenceMatcher(None, q, artist["name"].casefold()).ratio() > 0.85:
            return f"Playing {artist['name']}.", job(context=artist["uri"])
        if track:
            return f"Playing {track['name']} by {track['artists'][0]['name']}.", job(uri=track["uri"])
        if plist:
            return f"Playing the {plist['name']} playlist.", job(context=plist["uri"])
        return None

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
        import json as _json
        import spotipy
        from spotipy.oauth2 import SpotifyOAuth
        # Use the browsing scopes only if the saved sign-in already has them; otherwise
        # stay on playback-only so nothing ever stops to ask for a new sign-in.
        granted = set()
        try:
            granted = set(_json.loads(open(self.cfg["cache_file"]).read()).get("scope", "").split())
        except (OSError, ValueError):
            pass
        self.can_browse = set(SCOPES_FULL.split()) <= granted
        auth = SpotifyOAuth(
            client_id=env["SPOTIFY_CLIENT_ID"],
            client_secret=env.get("SPOTIFY_CLIENT_SECRET", ""),
            redirect_uri=env.get("SPOTIFY_REDIRECT_URI", "http://127.0.0.1:8888/callback"),
            scope=SCOPES_FULL if self.can_browse else SCOPES_BASIC,
            cache_path=self.cfg["cache_file"],
            open_browser=False,
        )
        self._client = spotipy.Spotify(auth_manager=auth, requests_timeout=8, retries=0)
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
        def resume():
            if self._is_local() or not self.cfg.get("only_local", True):
                sp.start_playback(device_id=self._device_id) if self._is_local() and self._device_id else sp.start_playback()
                return
            dev = self._local_device(sp)
            if dev:
                sp.transfer_playback(dev, force_play=True)   # carry on here, from where you left off
            else:
                sp.start_playback()
        api = {
            "play": resume,
            "pause": lambda: sp.pause_playback(),
            "next": lambda: sp.next_track(),
            "prev": lambda: sp.previous_track(),
            "seek": lambda: sp.seek_track(arg),
        }
        if action == "play_uri" and sp is not None:
            a = arg
            kw = {}
            if a["context_uri"]:
                kw["context_uri"] = a["context_uri"]
                if a["uri"] and a["uri"].startswith("spotify:track:"):
                    kw["offset"] = {"uri": a["uri"]}
            elif a["uris"]:
                kw["uris"] = a["uris"]
                if a["uri"] in a["uris"]:
                    kw["offset"] = {"position": a["uris"].index(a["uri"])}
            elif a["uri"].startswith("spotify:track:"):
                kw["uris"] = [a["uri"]]
            else:
                kw["context_uri"] = a["uri"]      # album / artist / playlist
            self._start_here(sp, **kw)
            return
        if action == "dj_more" and sp is not None:
            self._dj_more(sp)
            return
        if action == "queue" and sp is not None:
            dev = self._local_device(sp)
            sp.add_to_queue(arg, device_id=dev)
            return
        if action == "shuffle_quiet" and sp is not None:
            try:
                sp.shuffle(arg, device_id=self._device_id)
            except Exception as exc:
                if getattr(exc, "http_status", None) == 429:
                    raise
                log.info("couldn't set shuffle: %s", exc)
            return
        if action == "shuffle" and sp is not None:
            sp.shuffle(arg, device_id=self._local_device(sp))
            return
        if action == "search" and sp is not None:
            res = sp.search(q=arg, type="track,playlist", limit=1)
            tracks = (res.get("tracks") or {}).get("items") or []
            lists = (res.get("playlists") or {}).get("items") or []
            lists = [p for p in lists if p]
            if tracks:
                self._start_here(sp, uris=[tracks[0]["uri"]])
            elif lists:
                self._start_here(sp, context_uri=lists[0]["uri"])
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


    # =====================================================================
    # Browsing: what's shown on the Browse screen, and playing from it.
    # Spotify's 2026 Development Mode limits apply: search returns at most 10 per
    # type, and only your own playlists can be opened as a track list (any
    # playlist can still be played).
    # =====================================================================
    def browse(self, view, **args):
        threading.Thread(target=self._browse, args=(view, args), daemon=True).start()

    def _browse(self, view, args):
        sp = self._client_or_none()
        if sp is None:
            self.browsed.emit(view, {"error": "signin"})
            return
        if not self.can_browse:
            self.browsed.emit(view, {"error": "scopes"})
            return
        try:
            data = getattr(self, "_view_" + view)(sp, **args)
            self.browsed.emit(view, data)
        except Exception as exc:
            code = getattr(exc, "http_status", None)
            log.warning("browse %s failed: %s", view, exc)
            self.browsed.emit(view, {"error": "forbidden" if code == 403 else "failed", "message": str(exc)[:120]})

    # ---------- shaping Spotify's objects into simple cards ----------
    @staticmethod
    def _img(images, small=False):
        images = images or []
        if not images:
            return ""
        return (images[-1] if small and len(images) > 1 else images[0]).get("url", "")

    def _card(self, o):
        if not o:
            return None
        kind = o.get("type")
        if kind == "track":
            album = o.get("album") or {}
            return {"type": "track", "id": o.get("id"), "uri": o.get("uri"), "name": o.get("name", ""),
                    "sub": ", ".join(a.get("name", "") for a in o.get("artists", [])),
                    "image": self._img(album.get("images"), small=True), "ms": o.get("duration_ms", 0),
                    "album_uri": album.get("uri", "")}
        if kind == "album":
            return {"type": "album", "id": o.get("id"), "uri": o.get("uri"), "name": o.get("name", ""),
                    "sub": ", ".join(a.get("name", "") for a in o.get("artists", [])),
                    "image": self._img(o.get("images"))}
        if kind == "artist":
            return {"type": "artist", "id": o.get("id"), "uri": o.get("uri"), "name": o.get("name", ""),
                    "sub": "Artist", "image": self._img(o.get("images"))}
        if kind == "playlist":
            owner = (o.get("owner") or {})
            return {"type": "playlist", "id": o.get("id"), "uri": o.get("uri"), "name": o.get("name", ""),
                    "sub": owner.get("display_name") or "Playlist", "image": self._img(o.get("images")),
                    "own": owner.get("id") == getattr(self, "_me", None) or bool(o.get("collaborative"))}
        return None

    def _cards(self, objs):
        return [c for c in (self._card(o) for o in objs or []) if c]

    def _my_id(self, sp):
        if getattr(self, "_me", None) is None:
            self._me = (sp.me() or {}).get("id")
        return self._me

    # ---------- views ----------
    def _view_home(self, sp):
        self._my_id(sp)
        recent, seen = [], set()
        for row in (sp.current_user_recently_played(limit=30) or {}).get("items", []):
            # show the album/playlist you were in, if any, otherwise the song
            ctx = row.get("context") or {}
            key = ctx.get("uri") or (row.get("track") or {}).get("uri")
            if not key or key in seen:
                continue
            seen.add(key)
            card = self._card(row.get("track"))
            if card:
                if ctx.get("uri"):
                    card["context_uri"] = ctx["uri"]
                recent.append(card)
            if len(recent) >= 12:
                break
        artists = self._cards((sp.current_user_top_artists(limit=12, time_range="short_term") or {}).get("items"))
        playlists = self._cards((sp.current_user_playlists(limit=20) or {}).get("items"))
        return {"recent": recent, "artists": artists, "playlists": playlists}

    def _view_playlists(self, sp):
        self._my_id(sp)
        items, offset = [], 0
        while offset < 200:
            page = sp.current_user_playlists(limit=50, offset=offset) or {}
            items += page.get("items", [])
            if not page.get("next"):
                break
            offset += 50
        return {"items": self._cards(items)}

    def _view_liked(self, sp):
        rows = (sp.current_user_saved_tracks(limit=50) or {}).get("items", [])
        return {"items": self._cards([r.get("track") for r in rows])}

    def _view_search(self, sp, query=""):
        query = (query or "").strip()
        if not query:
            return {"query": "", "tracks": [], "artists": [], "albums": [], "playlists": []}
        res = sp.search(q=query, type="track,artist,album,playlist", limit=10) or {}
        pick = lambda k: self._cards((res.get(k) or {}).get("items"))
        return {"query": query, "tracks": pick("tracks"), "artists": pick("artists"),
                "albums": pick("albums"), "playlists": pick("playlists")}

    def _view_detail(self, sp, uri=""):
        kind, _, ident = uri.replace("spotify:", "").partition(":")
        if kind == "album":
            a = sp.album(ident)
            tracks = []
            for t in (a.get("tracks") or {}).get("items", []):
                t = dict(t, album={"images": a.get("images"), "uri": a.get("uri")})
                tracks.append(self._card(t))
            head = self._card(a)
            return {"head": head, "tracks": [t for t in tracks if t], "context_uri": a.get("uri"), "albums": []}
        if kind == "artist":
            a = sp.artist(ident)
            albums = sp._get(f"artists/{ident}/albums", include_groups="album,single", limit=20) or {}
            return {"head": self._card(a), "tracks": [], "albums": self._cards(albums.get("items")),
                    "context_uri": a.get("uri")}
        if kind == "playlist":
            p = sp.playlist(ident)
            head = self._card(p)
            tracks, note = [], ""
            try:
                page = sp._get(f"playlists/{ident}/items", limit=100) or {}
                for row in page.get("items", []):
                    tracks.append(self._card(row.get("item") or row.get("track")))
            except Exception as exc:
                if getattr(exc, "http_status", None) != 403:
                    raise
                note = "Spotify only lets Ori list songs in your own playlists. Tap play to hear this one."
            return {"head": head, "tracks": [t for t in tracks if t], "context_uri": p.get("uri"),
                    "albums": [], "note": note}
        if kind == "collection":   # liked songs
            liked = self._view_liked(sp)["items"]
            return {"head": {"type": "liked", "name": "Liked Songs", "sub": "Your library", "image": ""},
                    "tracks": liked, "context_uri": "", "albums": []}
        return {"error": "failed"}

    # ---------- playing ----------
    def _local_device(self, sp, wake=True):
        """The Ori speaker's Spotify Connect id (Soloist shows up as 'AI Clock').

        If Spotify doesn't list it (Soloist idle), wake Soloist with `ctl activate` and look
        again, so music starts on the clock instead of wherever you last listened."""
        def find():
            try:
                for d in (sp.devices() or {}).get("devices", []):
                    if (d.get("name") or "").casefold() == self.cfg["local_device"].casefold():
                        return d.get("id")
            except Exception:
                pass
            return None
        dev = find()
        if not dev and wake:
            try:
                self._soloist("activate")
            except Exception as exc:
                log.info("couldn't wake Soloist: %s", exc)
            for _ in range(6):
                time.sleep(0.5)
                dev = find()
                if dev:
                    break
        if dev:
            self._device_id = dev
        return dev or None

    def _start_here(self, sp, **kw):
        """start_playback on the clock; if Spotify says the device isn't ready, wake it and retry once."""
        dev = self._local_device(sp)
        if not dev:
            if self.cfg.get("only_local", True):
                self.status.emit("no_local_device")
                raise RuntimeError("AI Clock isn't showing in Spotify; is Soloist running and signed in?")
            sp.start_playback(**kw)      # only_local = false: play wherever Spotify is active
            return
        try:
            sp.start_playback(device_id=dev, **kw)
        except Exception as exc:
            if getattr(exc, "http_status", None) not in (404, 403, 502):
                raise
            log.info("clock not ready (%s); waking Soloist and retrying", exc)
            try:
                self._soloist("activate")
            except Exception:
                pass
            time.sleep(1.5)
            dev = self._local_device(sp, wake=False) or dev
            sp.start_playback(device_id=dev, **kw)

    def play_uri(self, uri, context_uri="", uris=None):
        self._dj_on(False)
        self._jobs.put(("play_uri", {"uri": uri, "context_uri": context_uri, "uris": uris or []}))
        self._wake.set()
        return ""

    def queue_uri(self, uri):
        self._jobs.put(("queue", uri))
        self._wake.set()
        return "Added to queue."

    def set_shuffle(self, on):
        self._jobs.put(("shuffle", bool(on)))
        self._wake.set()
        return ""

    # ---------- DJ mode ----------
    # Spotify's own DJ doesn't work on Soloist, so Jarvis is the DJ: Ori picks a set from
    # your music, plays it on the clock, and the voice service talks between songs.
    def dj_start(self, mood=""):
        mood = (mood or "").strip()
        sp = self._client_or_none()
        if sp is None:
            return {"ok": False, "say": "Spotify isn't signed in yet."}
        try:
            tracks = self._dj_pick(sp, mood)
        except Exception as exc:
            log.warning("DJ pick failed: %s", exc)
            return {"ok": False, "say": "Sorry, I couldn't reach Spotify."}
        if len(tracks) < 3:
            return {"ok": False, "say": "I couldn't find enough music for a DJ set."
                    + ("" if self.can_browse else " Ori needs the full Spotify sign-in for that.")}
        self.dj = {"on": True, "tracks": tracks, "mood": mood, "misses": 0, "extending": False}
        self.djChanged.emit(True)
        self._jobs.put(("play_uri", {"uri": "", "context_uri": "", "uris": [t["uri"] for t in tracks]}))
        self._jobs.put(("shuffle_quiet", False))   # keep Jarvis's running order
        self._fast_until = time.monotonic() + 8
        self._wake.set()
        log.info("DJ set: %d songs%s", len(tracks), f" ({mood})" if mood else "")
        return {"say": "", "first": tracks[0], "next": tracks[1], "count": len(tracks)}

    def _dj_on(self, on):
        if self.dj.get("on") != on:
            self.dj["on"] = on
            self.djChanged.emit(on)

    def dj_stop(self):
        was = self.dj["on"]
        self._dj_on(False)
        return "DJ off. The music carries on." if was else "I'm not DJing right now."

    def dj_state(self):
        d, s = self.dj, self.state
        if not d["on"]:
            return {"on": False}
        cur = s.get("track_id") or ""
        idx = next((i for i, t in enumerate(d["tracks"]) if t["id"] == cur or
                    (t["title"] == s.get("title") and t["artist"].split(",")[0] in (s.get("artist") or ""))), -1)
        if s.get("active") and cur and idx < 0:
            d["misses"] += 1
            if d["misses"] >= 4:               # something else is playing now: stop DJing quietly
                self._dj_on(False)
                log.info("DJ off: you're playing something else")
                return {"on": False}
        else:
            d["misses"] = 0
        progress = s.get("progress_ms", 0)
        if s.get("playing"):
            progress += int((time.time() - s.get("stamp", time.time())) * 1000)
        if idx >= len(d["tracks"]) - 3 and not d["extending"]:
            d["extending"] = True
            self._jobs.put(("dj_more", None))
            self._wake.set()
        return {"on": True, "playing": bool(s.get("playing")), "index": idx, "mood": d["mood"],
                "current": d["tracks"][idx] if idx >= 0 else {"id": cur, "title": s.get("title", ""), "artist": s.get("artist", "")},
                "next": d["tracks"][idx + 1] if 0 <= idx < len(d["tracks"]) - 1 else None,
                "progress_ms": progress, "remaining_ms": max(0, s.get("duration_ms", 0) - progress)}

    def _dj_more(self, sp):
        d = self.dj
        try:
            have = {t["uri"] for t in d["tracks"]}
            more = [t for t in self._dj_pick(sp, d["mood"]) if t["uri"] not in have][:15]
            for t in more:
                sp.add_to_queue(t["uri"], device_id=self._device_id)
            d["tracks"] += more
            log.info("DJ: queued %d more songs", len(more))
        except Exception as exc:
            log.info("DJ couldn't add more songs: %s", exc)
        finally:
            d["extending"] = False

    def _dj_pick(self, sp, mood, size=40):
        """A mixed set: for a mood, matching playlists (yours first); otherwise your top songs,
        liked songs, recent plays and a few of your playlists. No artist twice in a row."""
        import random
        pool = {}
        def add(t, src):
            if not t or t.get("is_local") or not str(t.get("uri", "")).startswith("spotify:track:"):
                return
            pool.setdefault(t["uri"], {"uri": t["uri"], "id": t.get("id") or "", "title": t.get("name") or "",
                                       "artist": ", ".join(a.get("name", "") for a in (t.get("artists") or [])[:2]),
                                       "src": src})
        def safe(fn):
            try:
                fn()
            except Exception as exc:
                log.info("DJ source skipped: %s", exc)
        def playlist_tracks(pid, n, src):
            try:
                rows = (sp.playlist_items(pid, limit=50, additional_types=("track",)) or {}).get("items", [])
            except Exception:
                rows = (sp._get(f"playlists/{pid}/items", limit=50) or {}).get("items", [])
            rows = [r.get("track") or r.get("item") for r in rows]
            random.shuffle(rows)
            for t in rows[:n]:
                add(t, src)
        mine = []
        if self.can_browse:
            safe(lambda: mine.extend(p for p in (sp.current_user_playlists(limit=50) or {}).get("items", []) if p))
        if mood:
            words = [w for w in mood.casefold().split() if len(w) > 2] or [mood.casefold()]
            for p in [p for p in mine if any(w in (p.get("name") or "").casefold() for w in words)][:3]:
                safe(lambda p=p: playlist_tracks(p["id"], 20, "your playlist"))
            def search_lists():
                lists = [p for p in ((sp.search(q=mood, type="playlist", limit=4) or {}).get("playlists") or {}).get("items") or [] if p]
                for p in lists[:3]:
                    safe(lambda p=p: playlist_tracks(p["id"], 15, "playlist"))
            safe(search_lists)
            safe(lambda: [add(t, "search") for t in ((sp.search(q=mood, type="track", limit=20) or {}).get("tracks") or {}).get("items") or []])
        if not mood or len(pool) < 15:
            if self.can_browse:
                for rng in ("short_term", "medium_term"):
                    safe(lambda rng=rng: [add(t, "top") for t in (sp.current_user_top_tracks(limit=25, time_range=rng) or {}).get("items", [])])
                def liked():
                    rows = (sp.current_user_saved_tracks(limit=50, offset=random.choice((0, 0, 50, 100))) or {}).get("items", [])
                    random.shuffle(rows)
                    for r in rows[:20]:
                        add(r.get("track"), "liked")
                safe(liked)
                safe(lambda: [add(r.get("track"), "recent") for r in (sp.current_user_recently_played(limit=20) or {}).get("items", [])])
                for p in random.sample(mine, min(3, len(mine))):
                    safe(lambda p=p: playlist_tracks(p["id"], 10, "your playlist"))
        tracks = list(pool.values())
        random.shuffle(tracks)
        ordered = []
        while tracks and len(ordered) < size:
            last = ordered[-1]["artist"] if ordered else None
            pick = next((t for t in tracks if t["artist"] != last), tracks[0])
            tracks.remove(pick)
            ordered.append(pick)
        return ordered
