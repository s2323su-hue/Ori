"""Singapore bus arrivals for your favourite places (LTA DataMall).

Settings (~/.config/ori/ori.toml):
    [[buses.places]]
    name = "Home"
    stop = "83139"        # the 5-digit code on the bus stop sign
    walk = 4              # minutes to walk there (for "leave in 1 min")
    icon = "home"         # home | school | pin
    nudge = "07:10-07:50" # optional: Jarvis tells you when to leave in this window
    nudge_days = "weekdays"   # every day | weekdays | weekends
    buses = ["103", "117"]    # optional: only these services count for the nudge

Key: a free LTA DataMall AccountKey (datamall.lta.gov.sg) in
~/.config/ori/keys/lta.env as  LTA_KEY=...

The place on screen is checked every 20 s, the others every minute (for their
"[bus] in N min" chips). Minutes are worked out from LTA's arrival times every
few seconds in between, without asking LTA again. Stop names come from LTA's
bus stop list, downloaded once a week.
"""
import datetime as dt
import json
import logging
import threading
import time
import urllib.error
import urllib.request

from PySide6.QtCore import QObject, Signal

from ..core.config import STATE_DIR, read_env_file
from ..core.log import RepeatFilter

log = logging.getLogger("buses")
API = "https://datamall2.mytransport.sg/ltaodataservice"
STOPS_CACHE = STATE_DIR / "bus_stops.json"
LOADS = {"SEA": ("Seats available", "seats"), "SDA": ("Standing room", "standing"), "LSD": ("Very full", "full")}
TYPES = {"SD": "Single deck", "DD": "Double decker", "BD": "Bendy bus"}


def _minutes(iso, now):
    if not iso:
        return None
    try:
        t = dt.datetime.fromisoformat(iso)
    except ValueError:
        return None
    return max(0, int((t - now).total_seconds() // 60))


class BusService(QObject):
    changed = Signal(dict)

    def __init__(self, cfg, net):
        super().__init__()
        self.cfg = cfg
        self.net = net
        self.places = [p for p in cfg.get("places", []) if str(p.get("stop", "")).strip()]
        self.current = 0
        self.raw = {}          # stop code -> (fetched at, Services list)
        self.stops = {}        # stop code -> {"name", "road"}
        self.status = "loading"
        self._wake = threading.Event()
        self._repeat = RepeatFilter(log)
        self.nudge = None      # set by main: called with what Jarvis should say
        self._nudged = {}      # (stop, service) -> don't nudge again before this time
        self._watch = None     # one-off "tell me when to leave": {"idx", "until"}
        if cfg.get("enabled", True):
            threading.Thread(target=self._run, name="buses", daemon=True).start()

    # ---------- public ----------
    def select(self, index):
        if 0 <= int(index) < len(self.places):
            self.current = int(index)
            self._emit()
            self._wake.set()
        return ""

    def refresh(self):
        self._wake.set()
        return ""

    def next_bus(self, place=""):
        """Voice: "when's my bus" (current place), "when's the bus from school"."""
        idx = self.current
        if place:
            for i, p in enumerate(self.places):
                if place.casefold() in p.get("name", "").casefold():
                    idx = i
        if not self.places:
            return "No bus stops are set up yet."
        services = self._services(idx)
        if not services:
            return f"I don't have bus times for {self.places[idx]['name']} right now."
        first = services[0]
        when = "arriving now" if first["eta"] == 0 else f"in {first['eta']} minute{'s' if first['eta'] != 1 else ''}"
        walk = int(self.places[idx].get("walk", 0) or 0)
        tip = ""
        if walk:
            leave = first["eta"] - walk
            tip = " Leave now." if 0 <= leave <= 1 else f" Leave in {leave} minutes." if leave > 1 else ""
        return f"The {first['no']} is {when}.{tip}"

    def watch(self, place="", minutes=45):
        """Voice: "tell me when to leave (for the bus from school)". Watches for the next 45 min."""
        if not self.places:
            return "No bus stops are set up yet."
        idx = self._place_index(place)
        self._watch = {"idx": idx, "until": time.time() + int(minutes) * 60}
        self._wake.set()
        name = self.places[idx].get("name", "")
        return f"Okay, I'll tell you when to leave for the bus{' from ' + name if name and len(self.places) > 1 else ''}."

    def _place_index(self, place):
        if place:
            for i, p in enumerate(self.places):
                if place.casefold() in p.get("name", "").casefold():
                    return i
        return self.current

    # ---------- leave-now nudges ----------
    @staticmethod
    def _in_window(p, now):
        windows = p.get("nudge") or []
        if isinstance(windows, str):
            windows = [windows]
        days = p.get("nudge_days", "every day")
        if isinstance(days, str):
            days = {"weekdays": range(5), "weekends": (5, 6)}.get(days.strip().lower(), range(7))
        if now.weekday() not in days:
            return False
        hm = now.strftime("%H:%M")
        for w in windows:
            try:
                start, end = (x.strip() for x in str(w).split("-"))
            except ValueError:
                continue
            start, end = start.zfill(5), end.zfill(5)
            if start <= hm <= end:
                return True
        return False

    def _nudge_active(self, i, now=None):
        if self._watch and self._watch["idx"] == i and time.time() < self._watch["until"]:
            return True
        return self._in_window(self.places[i], now or dt.datetime.now())

    def _check_nudges(self):
        if self.nudge is None:
            return
        now = dt.datetime.now()
        lead = int(self.cfg.get("nudge_lead", 1))       # say it when you have to leave within this many minutes
        for i, p in enumerate(self.places):
            if not self._nudge_active(i, now):
                continue
            walk = int(p.get("walk", 0) or 0)
            only = [str(x) for x in (p.get("buses") or [])]
            catchable = []         # (minutes until you must leave, eta, service)
            for s in self._services(i):
                if only and s["no"] not in only:
                    continue
                for eta in s["etas"]:
                    if eta - walk >= 0:
                        catchable.append((eta - walk, eta, s))
                        break
            if not catchable:
                continue
            catchable.sort(key=lambda c: c[0])
            leave, eta, s = catchable[0]
            key = (str(p["stop"]), s["no"])
            if leave > lead or time.time() < self._nudged.get(key, 0):
                continue
            self._nudged[key] = time.time() + (eta + 3) * 60
            later = next((c for c in catchable[1:]), None)
            when = "arriving now" if eta == 0 else f"{eta} minute{'s' if eta != 1 else ''} away"
            text = f"Time to leave. The {s['no']} is {when}."
            if later:
                text += f" If you miss it, the {later[2]['no']} comes in {later[1]} minutes."
            if self._watch and self._watch["idx"] == i:
                self._watch = None
            log.info("nudge: %s", text)
            try:
                self.nudge(text)
            except Exception as exc:
                log.info("couldn't nudge: %s", exc)
            return

    # ---------- shaping ----------
    def _services(self, idx):
        if not (0 <= idx < len(self.places)):
            return []
        code = str(self.places[idx]["stop"]).strip()
        _, services = self.raw.get(code, (0, []))
        now = dt.datetime.now(dt.timezone.utc).astimezone()
        out = []
        for s in services:
            buses = [s.get(k) or {} for k in ("NextBus", "NextBus2", "NextBus3")]
            etas = [m for m in (_minutes(b.get("EstimatedArrival"), now) for b in buses) if m is not None]
            if not etas:
                continue
            nb = buses[0]
            load_text, load = LOADS.get(nb.get("Load", ""), ("", ""))
            dest = self.stops.get(nb.get("DestinationCode", ""), {}).get("name", "")
            out.append({
                "no": s.get("ServiceNo", "?"), "to": dest, "eta": etas[0], "etas": etas[:3],
                "load": load, "loadText": load_text, "type": TYPES.get(nb.get("Type", ""), ""),
                "wheelchair": nb.get("Feature") == "WAB", "live": str(nb.get("Monitored")) == "1",
            })
        out.sort(key=lambda x: (x["eta"], x["no"]))
        return out

    def _emit(self):
        places = []
        for i, p in enumerate(self.places):
            services = self._services(i)
            soon = ((f"{services[0]['no']} arriving" if services[0]["eta"] == 0
                     else f"{services[0]['no']} in {services[0]['eta']} min") if services else "")
            places.append({"name": p.get("name", f"Place {i + 1}"), "stop": str(p.get("stop")),
                           "icon": p.get("icon", "home" if i == 0 else "pin"),
                           "walk": int(p.get("walk", 0) or 0), "soon": soon})
        cur = self.places[self.current] if self.places else {}
        code = str(cur.get("stop", "")).strip()
        stop = self.stops.get(code, {})
        fetched = self.raw.get(code, (0, []))[0]
        self.changed.emit({
            "places": places, "current": self.current, "services": self._services(self.current),
            "stopName": stop.get("name", ""), "stopRoad": stop.get("road", ""), "stopCode": code,
            "updated": int(time.time() - fetched) if fetched else -1, "status": self.status,
        })

    # ---------- worker ----------
    def _key(self):
        return self.cfg.get("key") or read_env_file(self.cfg["env_file"]).get("LTA_KEY", "")

    def _get(self, path):
        req = urllib.request.Request(API + path, headers={"AccountKey": self._key(), "accept": "application/json"})
        with urllib.request.urlopen(req, timeout=10) as resp:
            return json.loads(resp.read())

    def _load_stops(self):
        try:
            data = json.loads(STOPS_CACHE.read_text())
            if time.time() - data.get("at", 0) < 7 * 86400 and data.get("stops"):
                self.stops = data["stops"]
                return
        except (OSError, ValueError):
            pass
        stops, skip = {}, 0
        while skip < 20000:
            rows = self._get(f"/BusStops?$skip={skip}").get("value", [])
            for r in rows:
                stops[r.get("BusStopCode")] = {"name": r.get("Description", ""), "road": r.get("RoadName", "")}
            if len(rows) < 500:
                break
            skip += 500
        if stops:
            self.stops = stops
            try:
                STATE_DIR.mkdir(parents=True, exist_ok=True)
                STOPS_CACHE.write_text(json.dumps({"at": time.time(), "stops": stops}))
            except OSError:
                pass

    def _run(self):
        last_tick, last_status, woke = 0, None, True
        while True:
            try:
                if not self.places:
                    self.status = "no_places"
                elif not self._key():
                    self.status = "no_key"
                elif not self.net.wait_online(20):
                    self.status = "offline"
                else:
                    if not self.stops:
                        try:
                            self._load_stops()
                        except Exception as exc:
                            self._repeat.warn("stops", f"bus stop names unavailable: {exc}")
                    now = time.time()
                    for i, p in enumerate(self.places):
                        code = str(p["stop"]).strip()
                        age = now - self.raw.get(code, (0, []))[0]
                        if age >= (20 if i == self.current or self._nudge_active(i) else 60):
                            data = self._get(f"/v3/BusArrival?BusStopCode={code}")
                            self.raw[code] = (time.time(), data.get("Services", []))
                    self.status = "ok"
                    self._repeat.last.clear()
            except urllib.error.HTTPError as exc:
                self.status = "bad_key" if exc.code in (401, 403) else "error"
                self._repeat.warn("http", f"LTA said {exc.code}")
            except Exception as exc:
                self.status = "error"
                self._repeat.warn("down", f"LTA unreachable: {exc}")
            # Show changes straight away (a tap, a new status), and tick the minutes every 5 s.
            if woke or self.status != last_status or time.time() - last_tick >= 5:
                self._emit()
                if self.status == "ok":
                    self._check_nudges()
                last_tick, last_status = time.time(), self.status
            woke = self._wake.wait(5)
            self._wake.clear()
