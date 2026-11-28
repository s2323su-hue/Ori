"""Everything the QML interface can see and do goes through this one object."""
import datetime as dt
import threading
import time
from concurrent.futures import Future

from PySide6.QtCore import Property, QObject, Qt, QTimer, Signal, Slot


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

    nowPlayingChanged = Signal()
    nowPlaying = _prop("QVariantMap", "_nowPlaying", nowPlayingChanged)
    spotifyStatusChanged = Signal()
    spotifyStatus = _prop(str, "_spotifyStatus", spotifyStatusChanged)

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

    voiceChanged = Signal()
    voice = _prop("QVariantMap", "_voice", voiceChanged)
    knobsChanged = Signal()
    knobs = _prop(bool, "_knobs", knobsChanged)
    lyricsTuningChanged = Signal()
    lyricsTuning = _prop("QVariantMap", "_lyricsTuning", lyricsTuningChanged)

    # ---- one-shot signals for QML ----
    knob = Signal(int, str, int)        # knob, "turn"|"press"|"hold", direction
    volumeTouched = Signal()            # show the volume pill
    toast = Signal(str)                 # small message at the top
    powerMenu = Signal()

    clockWeightChanged = Signal()
    clockWeight = _prop(float, "_clockWeight", clockWeightChanged)
    clockSizeChanged = Signal()
    clockSize = _prop(float, "_clockSize", clockSizeChanged)
    clockFontChanged = Signal()
    clockFont = _prop(str, "_clockFont", clockFontChanged)

    _invoke = Signal(object)

    def __init__(self, cfg, dispatcher):
        super().__init__()
        self.cfg = cfg
        self.dispatcher = dispatcher
        d = cfg["display"]
        self._page = d.get("start_page", "clock")
        self._themeMode = d.get("theme", "auto")
        self._palette = d.get("palette", "blue")
        self._dark = False
        self._nowPlaying = {}
        self._spotifyStatus = ""
        self._lyrics = []
        self._lyricsStatus = "none"
        self._lyricsKey = ""
        self._weather = {}
        self._events = []
        self._calendarStatus = "loading"
        self._devices = []
        self._scenes = []
        self._roomsStatus = "loading"
        self._alarms = []
        self._timers = []
        self._ringing = {}
        self._volume = 50
        self._muted = False
        self._voice = {"state": "idle"}
        self._knobs = False
        self._lyricsTuning = dict(cfg.get("lyrics", {}))
        self._clockWeight = float(d.get("clock_weight", 16))
        self._clockSize = float(d.get("clock_size", 420))
        self._clockFont = str(d.get("clock_font", "Fredoka"))
        self._ui_thread = threading.current_thread()
        self._invoke.connect(self._run_invoke, Qt.QueuedConnection)

        self._themeTimer = QTimer(self)
        self._themeTimer.setInterval(30_000)
        self._themeTimer.timeout.connect(self._update_dark)
        self._themeTimer.start()
        self._update_dark()

    # ---------- generic setter ----------
    def set(self, name, value):
        if getattr(self, "_" + name) != value:
            setattr(self, "_" + name, value)
            getattr(self, name + "Changed").emit()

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
    def _update_dark(self):
        mode = self._themeMode
        if mode == "auto":
            now = dt.datetime.now().strftime("%H:%M")
            start, end = self.cfg["display"]["dark_from"], self.cfg["display"]["dark_until"]
            dark = (now >= start or now < end) if start > end else (start <= now < end)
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

    @Slot(result=float)
    def now(self):
        return time.time()
