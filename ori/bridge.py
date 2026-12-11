"""Everything the QML interface can see and do goes through this one object."""
import datetime as dt
import threading
import time
from concurrent.futures import Future

from PySide6.QtCore import Property, QObject, Qt, QTimer, Signal, Slot


# YouTube's TV version (youtube.com/tv) only opens for TV-like browsers. It signs in
# by scanning a QR code / entering a code on your phone, so there's no Google
# password typed into Ori (Google blocks that in built-in browsers).
# Ori says it's an LG webOS TV: those have a pointer remote, so YouTube accepts
# direct clicks on tiles, which is what a tap on the touch screen becomes.
YOUTUBE_TV_UA = ("Mozilla/5.0 (Web0S; Linux/SmartTV) AppleWebKit/537.36 (KHTML, like Gecko) "
                 "Chrome/87.0.4280.88 Safari/537.36 WebAppManager")

# YouTube's phone-style site, as Firefox on an Android tablet. Google blocks sign-in
# from browsers built into apps, but lets this identity through.
YOUTUBE_MOBILE_UA = "Mozilla/5.0 (Android 14; Tablet; rv:133.0) Gecko/133.0 Firefox/133.0"

# Netflix and Disney+ are happiest when the browser says it's a Chromebook.
CHROMEOS_UA = ("Mozilla/5.0 (X11; CrOS aarch64 15917.71.0) AppleWebKit/537.36 "
               "(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36")


def _prop(kind, attr, signal):
    return Property(kind, lambda self: getattr(self, attr), notify=signal)


class Bridge(QObject):
    # ---- properties QML binds to ----
    pageChanged = Signal()
    page = _prop(str, "_page", pageChanged)
    darkChanged = Signal()
    dark = _prop(bool, "_dark", darkChanged)
    themeModeChanged = Signal()
    themeMode = _prop(str, "_themeMode", themeModeChanged)
    paletteChanged = Signal()
    palette = _prop(str, "_palette", paletteChanged)
    # Wallpaper behind every page: "off", "forest" (by time of day), "album" (blurred
    # album art while music plays), "photo" (your own), "auto" (album while playing, else photo/forest).
    # Theme: "bubble" (the original: plain background, coloured bubbly digits) or
    # "glass" (Liquid Glass: wallpaper behind everything, glass panels, glass digits).
    styleChanged = Signal()
    style = _prop(str, "_style", styleChanged)
    wallpaperChanged = Signal()
    wallpaper = _prop(str, "_wallpaper", wallpaperChanged)
    wallpaperPhotoChanged = Signal()
    wallpaperPhoto = _prop(str, "_wallpaperPhoto", wallpaperPhotoChanged)
    wallpaperPhotosChanged = Signal()
    wallpaperPhotos = _prop("QVariantList", "_wallpaperPhotos", wallpaperPhotosChanged)   # [{name, url}]
    photoPickChanged = Signal()
    photoPick = _prop(str, "_photoPick", photoPickChanged)      # "" = shuffle (remembered)
    photoCodeChanged = Signal()
    photoCode = _prop(str, "_photoCode", photoCodeChanged)      # for the phone upload page
    djOnChanged = Signal()
    djOn = _prop(bool, "_djOn", djOnChanged)                        # Jarvis DJ mode is playing
    shareIpChanged = Signal()
    shareIp = _prop(str, "_shareIp", shareIpChanged)               # e.g. 192.168.1.23:8790
    wardrobeChanged = Signal()
    wardrobe = _prop("QVariantMap", "_wardrobe", wardrobeChanged)     # services/wardrobe.py view()
    photoAddressChanged = Signal()
    photoAddress = _prop(str, "_photoAddress", photoAddressChanged)

    nowPlayingChanged = Signal()
    nowPlaying = _prop("QVariantMap", "_nowPlaying", nowPlayingChanged)
    spotifyStatusChanged = Signal()
    spotifyStatus = _prop(str, "_spotifyStatus", spotifyStatusChanged)

    browseChanged = Signal()
    browse = _prop("QVariantMap", "_browse", browseChanged)
    lyricsChanged = Signal()
    lyrics = _prop("QVariantList", "_lyrics", lyricsChanged)
    lyricsStatusChanged = Signal()
    lyricsStatus = _prop(str, "_lyricsStatus", lyricsStatusChanged)

    weatherChanged = Signal()
    weather = _prop("QVariantMap", "_weather", weatherChanged)

    eventsChanged = Signal()
    events = _prop("QVariantList", "_events", eventsChanged)
    calendarStatusChanged = Signal()
    calendarStatus = _prop(str, "_calendarStatus", calendarStatusChanged)
    busesChanged = Signal()
    buses = _prop("QVariantMap", "_buses", busesChanged)
    tasksChanged = Signal()
    tasks = _prop("QVariantList", "_tasks", tasksChanged)
    tasksStatusChanged = Signal()
    tasksStatus = _prop(str, "_tasksStatus", tasksStatusChanged)

    devicesChanged = Signal()
    devices = _prop("QVariantList", "_devices", devicesChanged)
    scenesChanged = Signal()
    scenes = _prop("QVariantList", "_scenes", scenesChanged)
    roomsStatusChanged = Signal()
    roomsStatus = _prop(str, "_roomsStatus", roomsStatusChanged)

    alarmsChanged = Signal()
    alarms = _prop("QVariantList", "_alarms", alarmsChanged)
    timersChanged = Signal()
    timers = _prop("QVariantList", "_timers", timersChanged)
    ringingChanged = Signal()
    ringing = _prop("QVariantMap", "_ringing", ringingChanged)

    volumeChanged = Signal()
    volume = _prop(int, "_volume", volumeChanged)
    mutedChanged = Signal()
    muted = _prop(bool, "_muted", mutedChanged)

    volumeMax = Property(int, lambda self: int(self.cfg["audio"].get("volume_max", 100)), constant=True)
    appChanged = Signal()
    app = _prop(str, "_app", appChanged)
    appModeChanged = Signal()
    appMode = _prop(str, "_appMode", appModeChanged)
    appUrlChanged = Signal()
    appUrl = _prop(str, "_appUrl", appUrlChanged)
    webAgentChanged = Signal()
    webAgent = _prop(str, "_webAgent", webAgentChanged)
    appsStatusChanged = Signal()
    appsStatus = _prop("QVariantMap", "_appsStatus", appsStatusChanged)
    voiceChanged = Signal()
    voice = _prop("QVariantMap", "_voice", voiceChanged)
    knobsChanged = Signal()
    knobs = _prop(bool, "_knobs", knobsChanged)
    lyricsStyleChanged = Signal()
    lyricsStyle = _prop(str, "_lyricsStyle", lyricsStyleChanged)
    lyricsBackdropChanged = Signal()
    lyricsBackdrop = _prop(str, "_lyricsBackdrop", lyricsBackdropChanged)
    backdropPhotosChanged = Signal()
    backdropPhotos = _prop("QVariantMap", "_backdropPhotos", backdropPhotosChanged)
    lyricsArtworkChanged = Signal()
    lyricsArtwork = _prop(bool, "_lyricsArtwork", lyricsArtworkChanged)
    lyricsTuningChanged = Signal()
    lyricsTuning = _prop("QVariantMap", "_lyricsTuning", lyricsTuningChanged)

    # ---- one-shot signals for QML ----
    knob = Signal(int, str, int)        # knob, "turn"|"press"|"hold", direction
    webKey = Signal(str)                # remote-control key for the open video app
    focusCommand = Signal(str)          # "start" | "pause" | "stop" | "break" for the Focus page
    focusChanged = Signal()
    focus = _prop("QVariantMap", "_focus", focusChanged)
    gardenChanged = Signal()
    garden = _prop("QVariantMap", "_garden", gardenChanged)   # {"date": "YYYY-MM-DD", "trees": [seed, ...], "minutes": n}
    volumeTouched = Signal()            # show the volume pill
    toast = Signal(str)                 # small message at the top
    powerMenu = Signal()
    showApps = Signal()                 # open/close the app view
    customiseClock = Signal()           # open the clock face editor

    clockWeightChanged = Signal()
    clockWeight = _prop(float, "_clockWeight", clockWeightChanged)
    clockSizeChanged = Signal()
    clockSize = _prop(float, "_clockSize", clockSizeChanged)
    clockFontChanged = Signal()
    clockFont = _prop(str, "_clockFont", clockFontChanged)
    clockFaceChanged = Signal()
    clockFace = _prop("QVariantMap", "_clockFace", clockFaceChanged)

    nightChanged = Signal()
    night = _prop(bool, "_night", nightChanged)
    nightModeChanged = Signal()
    nightMode = _prop(str, "_nightMode", nightModeChanged)
    nightSettings = Property("QVariantMap", lambda self: self._nightSettings, constant=True)
    nightScheduleChanged = Signal()
    nightSchedule = _prop(bool, "_nightSchedule", nightScheduleChanged)   # the nightly schedule on/off (remembered)

    _invoke = Signal(object)

    def __init__(self, cfg, dispatcher):
        super().__init__()
        self.cfg = cfg
        self.dispatcher = dispatcher
        d = cfg["display"]
        self._page = d.get("start_page", "clock")
        self._themeMode = d.get("theme", "auto")
        self._palette = d.get("palette", "blue")
        self._style = d.get("style", "bubble")
        self._wallpaper = d.get("wallpaper", cfg["display"].get("wallpaper", "auto"))
        self._wallpaperPhoto = ""             # chosen by services/photos.py
        self._wallpaperPhotos = []
        self._photoPick = ""
        self._photoCode = ""
        self._photoAddress = ""
        self._wardrobe = {}
        self._shareIp = ""
        self._djOn = False
        self._dark = False
        self._nowPlaying = {}
        self._spotifyStatus = ""
        self._lyrics = []
        self._browse = {}
        self._lyricsStatus = "none"
        self._lyricsKey = ""
        self._weather = {}
        self._events = []
        self._calendarStatus = "loading"
        self._buses = {"places": [], "services": [], "status": "loading", "current": 0}
        self._tasks = []
        self._tasksStatus = "loading"
        self._devices = []
        self._scenes = []
        self._roomsStatus = "loading"
        self._alarms = []
        self._timers = []
        self._ringing = {}
        self._volume = 50
        self._muted = False
        self._voice = {"state": "idle"}
        self._focus = {}
        self._garden = {}
        self._app = ""
        self._appMode = ""
        self._appUrl = ""
        self._webAgent = CHROMEOS_UA
        self._appsStatus = {}
        self._knobs = False
        self._lyricsTuning = dict(cfg.get("lyrics", {}))
        self._lyricsStyle = cfg.get("lyrics", {}).get("style", "stage")
        self._lyricsArtwork = bool(cfg.get("lyrics", {}).get("artwork", False))
        self._lyricsBackdrop = cfg.get("lyrics", {}).get("backdrop", "plain")
        self._backdropPhotos = {}
        self.scan_backdrops()
        face_defaults = {"face": "bubble", "font": str(d.get("clock_font", "Fredoka")), "size": 1.0,
                         "colour": "palette", "seconds": False, "h24": bool(d.get("clock_24h", True)),
                         "date": True, "weather": True, "widgets": True, "motion": True}
        self._clockFace = dict(face_defaults)
        self._nightSettings = dict(cfg.get("night", {}))
        self._nightSchedule = bool(self._nightSettings.get("enabled", True))
        self._restore_ui_state()
        self._clockFace = {**face_defaults, **self._clockFace}   # new options get their defaults
        self._clockWeight = float(d.get("clock_weight", 8))
        self._clockSize = float(d.get("clock_size", 480))
        self._clockFont = str(d.get("clock_font", "Fredoka"))
        self._night = False
        self._nightMode = "auto"        # "auto" | "on" | "off"
        self._backlight = _Backlight()
        self._ui_thread = threading.current_thread()
        self._invoke.connect(self._run_invoke, Qt.QueuedConnection)

        self._themeTimer = QTimer(self)
        self._themeTimer.setInterval(30_000)
        self._themeTimer.timeout.connect(self._update_dark)
        self._themeTimer.start()
        self._update_dark()

    # ---------- generic setter ----------
    # Choices made on the screen are remembered across restarts.
    REMEMBER = ("style", "wallpaper", "palette", "themeMode", "lyricsStyle", "lyricsArtwork", "lyricsBackdrop", "garden",
                "nightSchedule", "photoPick",
                "clockFace")

    def set(self, name, value):
        if getattr(self, "_" + name) != value:
            setattr(self, "_" + name, value)
            getattr(self, name + "Changed").emit()
            if name in self.REMEMBER:
                self._save_ui_state()

    def scan_backdrops(self):
        """Photos in ~/.local/share/ori/backdrops: cassette-*, mic-*, and your own."""
        from pathlib import Path
        from .core.config import DATA_DIR
        folder = DATA_DIR / "backdrops"
        found = {"cassette": [], "mic": [], "mine": []}
        if folder.exists():
            for f in sorted(folder.iterdir()):
                if f.suffix.lower() not in (".jpg", ".jpeg", ".png", ".webp"):
                    continue
                kind = "cassette" if f.name.startswith("cassette") else "mic" if f.name.startswith("mic") else "mine"
                found[kind].append(Path(f).as_uri())
        self.set("backdropPhotos", found)
        return found

    def _state_file(self):
        from .core.config import STATE_DIR
        return STATE_DIR / "ui.json"

    def _restore_ui_state(self):
        import json
        try:
            saved = json.loads(self._state_file().read_text())
        except (OSError, ValueError):
            return
        for name in self.REMEMBER:
            # Only a setting that already has its default (and the same type) is restored, so a
            # saved value can never stop Ori starting.
            current = getattr(self, "_" + name, None)
            if current is not None and name in saved and type(saved[name]) is type(current):
                setattr(self, "_" + name, saved[name])

    def _save_ui_state(self):
        import json
        try:
            self._state_file().write_text(json.dumps({n: getattr(self, "_" + n) for n in self.REMEMBER
                                                      if hasattr(self, "_" + n)}))
        except (OSError, TypeError, ValueError):
            pass

    # ---------- run on UI thread (used by the socket server) ----------
    def call_in_ui(self, fn, timeout=10):
        if threading.current_thread() is self._ui_thread:
            return fn()
        fut = Future()
        self._invoke.emit((fn, fut))
        return fut.result(timeout)

    def _run_invoke(self, item):
        fn, fut = item
        try:
            fut.set_result(fn())
        except Exception as exc:
            fut.set_exception(exc)

    def dispatch_from_any_thread(self, name, args=None):
        return self.call_in_ui(lambda: self.dispatcher.dispatch(name, args))

    # ---------- theme ----------
    @staticmethod
    def _in_window(start, end):
        now = dt.datetime.now().strftime("%H:%M")
        return (now >= start or now < end) if start > end else (start <= now < end)

    def _update_night(self):
        n = self._nightSettings
        if self._nightMode == "on":
            night = True
        elif self._nightMode == "off":
            night = False
        else:
            night = self._nightSchedule and self._in_window(n.get("from", "23:00"), n.get("until", "07:00"))
            # Morning/evening switch-over clears a manual choice.
        if night != self._night:
            self.set("night", night)
            self._backlight.set(1.0 - float(n.get("dim", 0.6)) if night else 1.0)
        return night

    def set_night(self, mode):
        """on / off / toggle: right now (until the next scheduled change).
        never: turn the nightly schedule off for good; schedule: turn it back on."""
        n = self._nightSettings
        hours = f"{n.get('from', '23:00')} to {n.get('until', '07:00')}"
        if mode in ("never", "disable"):
            self.set("nightSchedule", False)
            self.set("nightMode", "auto")
            self._update_dark()
            return "Night mode is off, and won't come on by itself any more."
        if mode in ("schedule", "enable"):
            self.set("nightSchedule", True)
            self.set("nightMode", "auto")
            self._update_dark()
            return f"Night mode will come on from {hours} again."
        if mode == "toggle":
            mode = "off" if self._night else "on"
        was = self._night
        self.set("nightMode", mode)
        self._update_dark()
        if mode == "off" and was and self._nightSchedule:
            return "Night mode is off until tomorrow night."
        return ""

    def _update_dark(self):
        if self._nightMode != "auto":
            # a manual on/off lasts until the next scheduled change
            n = self._nightSettings
            scheduled = self._in_window(n.get("from", "23:00"), n.get("until", "07:00"))
            if getattr(self, "_lastScheduled", None) is not None and scheduled != self._lastScheduled:
                self.set("nightMode", "auto")
            self._lastScheduled = scheduled
        else:
            n = self._nightSettings
            self._lastScheduled = self._in_window(n.get("from", "23:00"), n.get("until", "07:00"))
        if self._update_night():
            self.set("dark", True)
            return
        mode = self._themeMode
        if mode == "auto":
            dark = self._in_window(self.cfg["display"]["dark_from"], self.cfg["display"]["dark_until"])
        else:
            dark = mode == "dark"
        self.set("dark", dark)

    def set_theme(self, mode):
        if mode == "toggle":
            mode = "light" if self._dark else "dark"
        self.set("themeMode", mode)
        self._update_dark()

    # ---------- QML entry points ----------
    @Slot(str, "QVariantMap", result="QVariantMap")
    def run(self, name, args):
        return self.dispatcher.dispatch(name, args)

    @Slot(str)
    def go(self, page):
        self.set("page", page)

    # ---------- typing into web pages ----------
    _KEYS = {"Backspace": Qt.Key_Backspace, "Enter": Qt.Key_Return, "Tab": Qt.Key_Tab,
             "Left": Qt.Key_Left, "Right": Qt.Key_Right, "Up": Qt.Key_Up, "Down": Qt.Key_Down, "Escape": Qt.Key_Escape, "Space": Qt.Key_Space}

    def _send(self, key, text=""):
        from PySide6.QtGui import QGuiApplication, QKeyEvent
        from PySide6.QtCore import QCoreApplication, QEvent
        window = QGuiApplication.focusWindow()
        if window is None:
            return False
        try:
            for kind in (QEvent.KeyPress, QEvent.KeyRelease):
                event = QKeyEvent(kind, int(key), Qt.NoModifier, text)
                QCoreApplication.sendEvent(window, event)
        except Exception:
            import logging
            logging.getLogger("bridge").exception("key press failed")
            return False
        return True

    def _wtype(self, *args):
        """Type into whatever window is in front (Chromium), via the wtype tool."""
        import shutil, subprocess
        if not shutil.which("wtype"):
            return False
        subprocess.run(["wtype", *args], timeout=10, check=False)
        return True

    @Slot(str)
    def type_text(self, text):
        if self._appMode == "chromium" and self._wtype("--", text):
            return
        for ch in text:
            if ch == " ":
                self._send(Qt.Key_Space, " ")
            elif ch == "\n":
                self._send(Qt.Key_Return, "\r")
            else:
                code = ord(ch.upper()) if ch.isascii() and ch.isalnum() else 0
                self._send(code or Qt.Key_unknown, ch)

    @Slot(str)
    def press_key(self, name):
        if self._appMode == "chromium" and self._wtype("-k", {"Enter": "Return", "Backspace": "BackSpace"}.get(name, name)):
            return
        key = self._KEYS.get(name)
        if key is not None:
            self._send(key, {"Enter": "\r", "Tab": "\t", "Space": " ", "Backspace": "\b"}.get(name, ""))

    def _today_garden(self):
        today = dt.date.today().isoformat()
        g = dict(self._garden or {})
        if g.get("date") != today:
            g = {"date": today, "trees": [], "minutes": 0}
        return g

    @staticmethod
    def _find_wallpaper_photo():
        """Your own wallpaper: ~/.local/share/ori/wallpaper.jpg (or .png / .jpeg / .webp)."""
        from .core.config import DATA_DIR
        for ext in ("jpg", "jpeg", "png", "webp"):
            p = DATA_DIR / f"wallpaper.{ext}"
            if p.exists():
                return p.as_uri()
        return ""

    @Slot(int, int)
    def plant_tree(self, seed, minutes):
        """A focus round finished: add its tree to today's garden."""
        g = self._today_garden()
        g["trees"] = list(g.get("trees", [])) + [int(seed)]
        g["minutes"] = int(g.get("minutes", 0)) + int(minutes)
        self.set("garden", g)

    @Slot(result="QVariantMap")
    def today_garden(self):
        g = self._today_garden()
        if g != self._garden:
            self.set("garden", g)
        return g

    @Slot("QVariantMap")
    def set_focus(self, info):
        self.set("focus", dict(info))

    @Slot(result=float)
    def now(self):
        return time.time()


class _Backlight:
    """Real backlight control if the screen has one (/sys/class/backlight).
    Many HDMI screens don't; then Ori dims in software only."""

    def __init__(self):
        from pathlib import Path
        self.path = None
        for dev in sorted(Path("/sys/class/backlight").glob("*")):
            b, m = dev / "brightness", dev / "max_brightness"
            if b.exists() and m.exists():
                self.path, self.max = b, int(m.read_text().strip() or 255)
                break

    def set(self, level):
        if self.path is None:
            return
        try:
            self.path.write_text(str(max(1, int(self.max * level))))
        except OSError:
            pass   # no permission; software dimming still works
