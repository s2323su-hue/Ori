"""Alarms and timers. Owns its own file (~/.local/share/ori/alarms.json).

Fixes over the old clock_controls:
- editing an alarm keeps its repeat days and date (old save dropped them)
- "next alarm" respects repeat days
- fires on the minute boundary even if the UI was busy (old: only if second < 3)
- each alarm fires once per scheduled minute, never twice
"""
import datetime as dt
import json
import logging
import shutil
import subprocess
import threading
import uuid
from pathlib import Path

from PySide6.QtCore import QObject, QTimer, Signal

from ..core.config import DATA_DIR

log = logging.getLogger("alarms")
DAY_NAMES = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
SNOOZE_MIN = 9


class AlarmService(QObject):
    changed = Signal(list, list)   # alarms, timers
    ringing = Signal(dict)         # {} when silent, else {"kind","label","id","music"}
    music_wake = Signal(str)       # an alarm that wakes you with music: what to play
    dismissed = Signal(dict)       # you stopped it (not snoozed): what was ringing

    def __init__(self, cfg):
        super().__init__()
        self.cfg = cfg
        self.path = DATA_DIR / "alarms.json"
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.alarms = []
        self.timers = []       # {"id","label","ends": epoch, "total": seconds}
        self.active = {}
        self._fired = set()    # (alarm id, "YYYY-mm-dd HH:MM")
        self._snoozed = []     # {"ends": epoch, "label"}
        self._player = None
        self._load()
        self._timer = QTimer(self)
        self._timer.setInterval(1000)
        self._timer.timeout.connect(self._tick)
        self._timer.start()

    # ---------- storage ----------
    def _load(self):
        if self.path.exists():
            try:
                self.alarms = json.loads(self.path.read_text()).get("alarms", [])
            except Exception:
                log.exception("alarms file unreadable; starting empty")
        else:
            self.alarms = self._import_legacy()
            self._save()

    def _import_legacy(self):
        try:
            from PySide6.QtCore import QSettings
            raw = QSettings("AIClock", "AlarmsTimers").value("alarms_json", "")
            old = json.loads(raw) if raw else []
        except Exception:
            return []
        out = []
        for a in old if isinstance(old, list) else []:
            if not isinstance(a, dict) or not a.get("time"):
                continue
            days = a.get("schedule") or a.get("days") or []
            if isinstance(days, str):
                days = {"daily": list(range(7)), "weekdays": list(range(5)), "weekends": [5, 6]}.get(days, [])
            out.append(self._normal({"time": a["time"], "enabled": a.get("enabled", True),
                                     "days": days, "date": a.get("date", ""), "label": a.get("label", "")}))
        if out:
            log.info("imported %d alarms from the old app", len(out))
        return out

    def _save(self):
        tmp = self.path.with_suffix(".tmp")
        tmp.write_text(json.dumps({"alarms": self.alarms}, indent=1))
        tmp.replace(self.path)
        self._emit()

    def _emit(self):
        self.changed.emit([self._view(a) for a in sorted(self.alarms, key=lambda a: a["time"])],
                          [dict(t) for t in self.timers])

    @staticmethod
    def _normal(a):
        hh, mm = (int(x) for x in str(a["time"]).split(":")[:2])
        return {"id": a.get("id") or uuid.uuid4().hex[:8], "time": f"{hh:02d}:{mm:02d}",
                "enabled": bool(a.get("enabled", True)), "days": sorted({int(d) % 7 for d in a.get("days", [])}),
                "date": a.get("date", ""), "label": a.get("label", ""),
                "music": str(a.get("music") or "")}   # "" = chime; "liked" or a playlist/mood to wake up to

    def _view(self, a):
        days = a["days"]
        if not days:
            repeat = "Once" if not a["date"] else a["date"]
        elif len(days) == 7:
            repeat = "Every day"
        elif days == [0, 1, 2, 3, 4]:
            repeat = "Weekdays"
        elif days == [5, 6]:
            repeat = "Weekends"
        else:
            repeat = " ".join(DAY_NAMES[d] for d in days)
        nxt = self._next_fire(a)
        return {**a, "repeat": repeat, "next": nxt.isoformat(timespec="minutes") if nxt else ""}

    # ---------- public ----------
    def add(self, time, days=None, label="", date="", music=""):
        a = self._normal({"time": time, "days": days or [], "label": label, "date": date, "music": music})
        self.alarms.append(a)
        self._save()
        tune = "" if not a["music"] else " with your liked songs" if a["music"] == "liked" else f", with {a['music']} music"
        return f"Alarm set for {self._spoken(a['time'])}{tune}."

    def update(self, id, **fields):
        for i, a in enumerate(self.alarms):
            if a["id"] == id:
                merged = {**a, **{k: v for k, v in fields.items() if v is not None}}
                self.alarms[i] = self._normal(merged)   # keeps days/date unless changed
                self._save()
                return

    def remove(self, id):
        self.alarms = [a for a in self.alarms if a["id"] != id]
        self._save()

    def toggle(self, id):
        for a in self.alarms:
            if a["id"] == id:
                a["enabled"] = not a["enabled"]
        self._save()

    def start_timer(self, seconds, label=""):
        seconds = int(seconds)
        now = dt.datetime.now().timestamp()
        self.timers.append({"id": uuid.uuid4().hex[:8], "label": label or self._duration(seconds),
                            "ends": now + seconds, "total": seconds})
        self._emit()
        return f"Timer set for {self._duration(seconds)}."

    def cancel_timer(self, id=""):
        self.timers = [t for t in self.timers if id and t["id"] != id]
        self._emit()
        return "Timer cancelled."

    def next_alarm_text(self):
        upcoming = [(self._next_fire(a), a) for a in self.alarms if a["enabled"]]
        upcoming = [(n, a) for n, a in upcoming if n]
        if not upcoming:
            return "You don't have any alarms set."
        when, a = min(upcoming, key=lambda x: x[0])
        day = "today" if when.date() == dt.date.today() else (
            "tomorrow" if when.date() == dt.date.today() + dt.timedelta(days=1) else when.strftime("%A"))
        return f"Your next alarm is {day} at {self._spoken(a['time'])}."

    def dismiss(self, snoozing=False):
        if not self.active:
            return False
        was = dict(self.active)
        self._stop_sound()
        self.active = {}
        self.ringing.emit({})
        if not snoozing:
            self.dismissed.emit(was)
        return True

    def snooze(self):
        if not self.active:
            return False
        if self.active.get("kind") == "alarm":
            self._snoozed.append({"ends": dt.datetime.now().timestamp() + SNOOZE_MIN * 60,
                                  "label": self.active.get("label", ""), "music": self.active.get("music", "")})
        return self.dismiss(snoozing=True)

    def start_chime(self):
        """Wake-up music didn't start (Spotify offline?): fall back to the chime."""
        if self.active:
            self._start_sound()

    # ---------- scheduling ----------
    def _next_fire(self, a, now=None):
        if not a["enabled"]:
            return None
        now = now or dt.datetime.now()
        hh, mm = (int(x) for x in a["time"].split(":"))
        if a["date"] and not a["days"]:
            try:
                when = dt.datetime.combine(dt.date.fromisoformat(a["date"]), dt.time(hh, mm))
            except ValueError:
                return None
            return when if when > now else None
        for offset in range(0, 8):
            day = now.date() + dt.timedelta(days=offset)
            when = dt.datetime.combine(day, dt.time(hh, mm))
            if when <= now:
                continue
            if not a["days"] or day.weekday() in a["days"]:
                return when
        return None

    def _tick(self):
        now = dt.datetime.now()
        stamp = now.strftime("%Y-%m-%d %H:%M")
        today = now.weekday()
        for a in self.alarms:
            if not a["enabled"] or a["time"] != now.strftime("%H:%M"):
                continue
            if a["days"] and today not in a["days"]:
                continue
            if a["date"] and not a["days"] and a["date"] != now.date().isoformat():
                continue
            key = (a["id"], stamp)
            if key in self._fired:
                continue
            self._fired.add(key)
            if not a["days"]:
                a["enabled"] = False   # one-shot alarm
                self._save()
            self._ring("alarm", a.get("label") or "Alarm", a["id"], a.get("music", ""))

        epoch = now.timestamp()
        for t in list(self.timers):
            if t["ends"] <= epoch:
                self.timers.remove(t)
                self._emit()
                self._ring("timer", t["label"], t["id"])
        for s in list(self._snoozed):
            if s["ends"] <= epoch:
                self._snoozed.remove(s)
                self._ring("alarm", s["label"] or "Alarm", "snooze", s.get("music", ""))
        if len(self._fired) > 200:
            self._fired = {k for k in self._fired if k[1] == stamp}

    def _ring(self, kind, label, id, music=""):
        log.info("ringing %s %s%s", kind, label, f" (music: {music})" if music else "")
        self.active = {"kind": kind, "label": label, "id": id, "music": music,
                       "since": dt.datetime.now().timestamp()}
        self.ringing.emit(dict(self.active))
        if music:
            self.music_wake.emit(music)
        else:
            self._start_sound()

    def _start_sound(self):
        self._stop_sound()
        sound = self.cfg.get("alarm_sound") or str(Path(__file__).resolve().parent.parent / "assets" / "chime.wav")
        player = shutil.which("pw-play") or shutil.which("paplay")
        if not player or not Path(sound).exists():
            log.warning("no alarm sound player/file; visual alarm only")
            return
        stop = threading.Event()

        def loop():
            while not stop.is_set():
                proc = subprocess.Popen([player, sound], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                while proc.poll() is None:
                    if stop.wait(0.2):
                        proc.terminate()
                        return
                stop.wait(0.6)

        self._player = stop
        threading.Thread(target=loop, daemon=True).start()

    def _stop_sound(self):
        if self._player is not None:
            self._player.set()
            self._player = None

    # ---------- words ----------
    @staticmethod
    def _spoken(hhmm):
        t = dt.datetime.strptime(hhmm, "%H:%M")
        return t.strftime("%-I:%M %p").replace(":00 ", " ")

    @staticmethod
    def _duration(seconds):
        m, s = divmod(int(seconds), 60)
        h, m = divmod(m, 60)
        parts = []
        if h:
            parts.append(f"{h} hour" + ("s" if h > 1 else ""))
        if m:
            parts.append(f"{m} minute" + ("s" if m > 1 else ""))
        if s and not h:
            parts.append(f"{s} second" + ("s" if s > 1 else ""))
        return " ".join(parts) or "0 seconds"
