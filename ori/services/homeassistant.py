"""Home Assistant: lights, switches, fans, air-con and scenes.

A drop-in for the Tuya service: the same methods and the same `changed`
signal, so the Rooms page, the knobs and voice ("lights off", "relax scene",
"turn on the desk lamp") work unchanged.

Needs Home Assistant's address and a long-lived access token (in Home
Assistant: your profile > Security > Long-lived access tokens > Create):
  ~/.config/ori/keys/homeassistant.env
      HA_URL=http://homeassistant.local:8123
      HA_TOKEN=eyJ...

Checks Home Assistant every few seconds (and straight after each change), so
changes made in the Home Assistant app show up on Ori too.
"""
import json
import logging
import queue
import threading
import time
import urllib.error
import urllib.request

from PySide6.QtCore import QObject, Signal

from ..core.config import read_env_file
from ..core.log import RepeatFilter

log = logging.getLogger("homeassistant")
DEVICE_DOMAINS = ("light", "switch", "fan", "climate", "input_boolean")
SCENE_DOMAINS = ("scene", "script")
ICONS = {"light": "bulb", "switch": "switch", "fan": "plug", "climate": "plug", "input_boolean": "switch"}


class HomeAssistantService(QObject):
    changed = Signal(list, list, str)   # devices, scenes, status

    def __init__(self, cfg, net):
        super().__init__()
        self.cfg = cfg
        self.net = net
        self.devices = []
        self.scenes = []
        self._jobs = queue.Queue()
        self._wake = threading.Event()
        # entity -> (on/off you asked for, until when): shown until Home Assistant agrees,
        # so a tile doesn't jump back while the light is still switching.
        self._expect = {}
        self._repeat = RepeatFilter(log)
        if cfg.get("enabled", True):
            threading.Thread(target=self._run, name="homeassistant", daemon=True).start()

    # ---------- public (same as the Tuya service) ----------
    def toggle(self, device_id):
        dev = self._find(device_id)
        if dev:
            self.set_power(device_id, not dev["on"])

    def set_power(self, device_id, on):
        dev = self._find(device_id)
        if dev:
            dev["on"] = bool(on)
            self._expect[device_id] = (bool(on), time.monotonic() + 5)
            self._emit()
            domain = device_id.split(".")[0]
            self._call(domain, "turn_on" if on else "turn_off", {"entity_id": device_id})

    def all_lights(self, on):
        lights = [d["id"] for d in self.devices if d["category"] == "light"]
        if not lights:
            return "I don't see any lights in Home Assistant."
        for d in self.devices:
            if d["category"] == "light":
                d["on"] = bool(on)
                self._expect[d["id"]] = (bool(on), time.monotonic() + 5)
        self._emit()
        self._call("light", "turn_on" if on else "turn_off", {"entity_id": lights})
        return "Lights on." if on else "Lights off."

    def set_brightness(self, device_id, percent):
        dev = self._find(device_id)
        if dev and dev["brightness"] >= 0:
            dev["brightness"] = int(percent)
            dev["on"] = int(percent) > 0
            self._expect[device_id] = (dev["on"], time.monotonic() + 5)
            self._emit()
            self._call("light", "turn_on", {"entity_id": device_id, "brightness_pct": int(percent)})

    def run_scene(self, scene_id):
        self._call(scene_id.split(".")[0], "turn_on", {"entity_id": scene_id})

    def scene_by_name(self, name):
        name = name.casefold().strip()
        for s in self.scenes:
            if name and name in s["name"].casefold():
                self.run_scene(s["id"])
                return f"{s['name']} on."
        return f"I couldn't find a scene called {name}."

    def device_by_name(self, name, on):
        name = name.casefold().strip()
        for d in self.devices:
            if name and name in d["name"].casefold():
                self.set_power(d["id"], on)
                return f"{d['name']} {'on' if on else 'off'}."
        return None

    def refresh(self):
        self._wake.set()

    # ---------- worker ----------
    def _find(self, device_id):
        return next((d for d in self.devices if d["id"] == device_id), None)

    def _emit(self, status="ok"):
        self.changed.emit([dict(d) for d in self.devices], list(self.scenes), status)

    def _call(self, domain, service, data):
        self._jobs.put((domain, service, data))
        self._wake.set()

    def _auth(self):
        env = read_env_file(self.cfg["env_file"])
        url = (self.cfg.get("url") or env.get("HA_URL") or "http://homeassistant.local:8123").rstrip("/")
        token = self.cfg.get("token") or env.get("HA_TOKEN") or ""
        return url, token

    def _request(self, method, path, body=None):
        url, token = self._auth()
        if not token:
            raise PermissionError("no token")
        req = urllib.request.Request(url + path, method=method,
                                     data=json.dumps(body).encode() if body is not None else None,
                                     headers={"Authorization": "Bearer " + token, "Content-Type": "application/json"})
        with urllib.request.urlopen(req, timeout=8) as resp:
            return json.loads(resp.read() or b"null")

    def _run(self):
        while True:
            try:
                if not self.net.wait_online(30):
                    self._emit("offline")
                else:
                    sent = False
                    while True:   # changes first, then fresh states
                        try:
                            domain, service, data = self._jobs.get_nowait()
                        except queue.Empty:
                            break
                        self._request("POST", f"/api/services/{domain}/{service}", data)
                        sent = True
                    if sent:
                        time.sleep(0.6)   # give the device a moment to actually switch
                    self._refresh()
                    self._repeat.last.clear()
            except PermissionError:
                self._repeat.warn("token", f"Home Assistant: no token. Put HA_URL and HA_TOKEN in {self.cfg['env_file']}")
                self._emit("not_configured")
                self._wake.wait(300)
                self._wake.clear()
                continue
            except urllib.error.HTTPError as exc:
                self._repeat.warn("http", f"Home Assistant said {exc.code} "
                                  f"({'token wrong or expired' if exc.code == 401 else exc.reason})")
                self._emit("error")
            except Exception as exc:
                self._repeat.warn("down", f"Home Assistant unreachable: {exc}")
                self._emit("offline")
            self._wake.wait(float(self.cfg.get("poll_seconds", 4)))
            self._wake.clear()

    def _wanted(self, entity_id, attrs):
        only = self.cfg.get("entities") or []
        if only:
            return entity_id in only
        if entity_id in (self.cfg.get("exclude") or []):
            return False
        return not attrs.get("hidden") and entity_id.split(".")[0] in DEVICE_DOMAINS

    def _refresh(self):
        states = self._request("GET", "/api/states") or []
        devices, scenes = [], []
        for st in states:
            eid, attrs, state = st.get("entity_id", ""), st.get("attributes") or {}, st.get("state")
            domain = eid.split(".")[0]
            name = (attrs.get("friendly_name") or eid).strip()
            if domain in SCENE_DOMAINS and eid not in (self.cfg.get("exclude") or []):
                scenes.append({"id": eid, "name": name})
                continue
            if not self._wanted(eid, attrs) or state in ("unavailable", "unknown", None):
                continue
            on = state not in ("off", "idle", "standby")
            want = self._expect.get(eid)
            if want:
                if want[0] == on or time.monotonic() > want[1]:
                    self._expect.pop(eid, None)   # confirmed (or gave up waiting)
                else:
                    on = want[0]                   # still switching: keep showing your tap
            bright = -1
            modes = attrs.get("supported_color_modes") or []
            if domain == "light" and any(m != "onoff" for m in modes):
                b = attrs.get("brightness")
                bright = int(round((b or 0) * 100 / 255)) if on else 0
            devices.append({
                "id": eid, "name": name, "category": domain, "icon": ICONS.get(domain, "plug"),
                "on": on, "brightness": bright,
                "detail": (f"{attrs.get('current_temperature')}°" if domain == "climate"
                           and attrs.get("current_temperature") is not None else ""),
            })
        order = {d: i for i, d in enumerate(DEVICE_DOMAINS)}
        self.devices = sorted(devices, key=lambda x: (order.get(x["category"], 9), x["name"].casefold()))
        self.scenes = sorted(scenes, key=lambda s: (s["id"].startswith("script."), s["name"].casefold()))
        self._emit()
