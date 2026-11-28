"""Tuya lights, plugs and scenes.

One shared login (the old code logged in on every call) and one batched
status request per refresh instead of two requests per device.
"""
import json
import logging
import queue
import threading
import time
from pathlib import Path

from PySide6.QtCore import QObject, Signal

from ..core.config import read_env_file
from ..core.log import RepeatFilter

log = logging.getLogger("tuya")
POWER_CODES = {"dd": "switch_led", "kg": "switch_1", "cz": "switch_1", "tdq": "switch_1"}
ICONS = {"dd": "bulb", "kg": "switch", "cz": "plug", "tdq": "switch"}


class TuyaService(QObject):
    changed = Signal(list, list, str)   # devices, scenes, status

    def __init__(self, cfg, net):
        super().__init__()
        self.cfg = cfg
        self.net = net
        self.devices = []
        self.scenes = []
        self._api = None
        self._login_at = 0
        self._jobs = queue.Queue()
        self._repeat = RepeatFilter(log)
        if cfg.get("enabled", True):
            threading.Thread(target=self._run, name="tuya", daemon=True).start()

    # ---------- public ----------
    def toggle(self, device_id):
        dev = self._find(device_id)
        if dev:
            self.set_power(device_id, not dev["on"])

    def set_power(self, device_id, on):
        dev = self._find(device_id)
        if dev:
            dev["on"] = bool(on)
            self._emit()
            self._jobs.put(("power", device_id, bool(on)))

    def all_lights(self, on):
        for dev in self.devices:
            if dev["category"] == "dd":
                self.set_power(dev["id"], on)
        return "Lights on." if on else "Lights off."

    def set_brightness(self, device_id, percent):
        dev = self._find(device_id)
        if dev and dev.get("bright_code"):
            dev["brightness"] = int(percent)
            self._emit()
            self._jobs.put(("bright", device_id, int(percent)))

    def run_scene(self, scene_id):
        self._jobs.put(("scene", scene_id, None))

    def scene_by_name(self, name):
        name = name.casefold().strip()
        for s in self.scenes:
            if name in s["name"].casefold():
                self.run_scene(s["id"])
                return f"{s['name']} scene on."
        return f"I couldn't find a scene called {name}."

    def device_by_name(self, name, on):
        name = name.casefold().strip()
        for d in self.devices:
            if name and name in d["name"].casefold():
                self.set_power(d["id"], on)
                return f"{d['name']} {'on' if on else 'off'}."
        return None

    def refresh(self):
        self._jobs.put(("refresh", None, None))

    # ---------- worker ----------
    def _find(self, device_id):
        return next((d for d in self.devices if d["id"] == device_id), None)

    def _emit(self, status="ok"):
        self.changed.emit([dict(d) for d in self.devices], list(self.scenes), status)

    def _api_or_login(self):
        # Tuya tokens last ~2 h; re-login every 90 min.
        if self._api is None or time.monotonic() - self._login_at > 5400:
            from tuya_connector import TuyaOpenAPI
            env = read_env_file(self.cfg["env_file"])
            api = TuyaOpenAPI(env["TUYA_ENDPOINT"], env["TUYA_ACCESS_ID"], env["TUYA_ACCESS_SECRET"])
            res = api.connect()
            if res.get("success") is not True:
                raise RuntimeError(res.get("msg", "Tuya login failed"))
            self._api, self._login_at = api, time.monotonic()
        return self._api

    @staticmethod
    def _ok(res, what):
        if res.get("success") is not True:
            raise RuntimeError(f"{what}: {res.get('code')} {res.get('msg')}")
        return res.get("result")

    def _run(self):
        next_refresh = 0
        while True:
            timeout = max(0.5, next_refresh - time.monotonic())
            try:
                job = self._jobs.get(timeout=timeout)
            except queue.Empty:
                job = ("refresh", None, None)
            if not self.net.wait_online(30):
                self._emit("offline")
                continue
            try:
                kind, target, value = job
                api = self._api_or_login()
                if kind == "power":
                    dev = self._find(target)
                    self._command(api, target, dev["code"], value)
                elif kind == "bright":
                    dev = self._find(target)
                    if value != dev.get("brightness"):
                        continue   # a newer knob position is queued; skip this one
                    self._command(api, target, dev["bright_code"], dev["bright_min"] + int(
                        (dev["bright_max"] - dev["bright_min"]) * value / 100))
                elif kind == "scene":
                    self._ok(api.post(f"/v2.0/cloud/scene/rule/{target}/actions/trigger"), "scene")
                if kind == "refresh" or time.monotonic() >= next_refresh:
                    self._refresh(api)
                    next_refresh = time.monotonic() + float(self.cfg.get("refresh_seconds", 120))
                self._repeat.clear("tuya")
            except Exception as exc:
                self._api = None
                self._repeat.warn("tuya", f"tuya error: {exc}")
                self._emit("error")
                next_refresh = time.monotonic() + 60

    def _command(self, api, device_id, code, value):
        self._ok(api.post(f"/v1.0/iot-03/devices/{device_id}/commands",
                          {"commands": [{"code": code, "value": value}]}), "command")

    def _refresh(self, api):
        inventory = json.loads(Path(self.cfg["devices_file"]).read_text())
        if isinstance(inventory, dict):
            inventory = inventory.get("devices", [])
        known = [d for d in inventory if d.get("category") in POWER_CODES and d.get("id")]
        ids = [d["id"] for d in known]

        statuses, online = {}, {}
        for i in range(0, len(ids), 20):
            chunk = ",".join(ids[i:i + 20])
            for row in self._ok(api.get(f"/v1.0/iot-03/devices/status?device_ids={chunk}"), "status") or []:
                statuses[row.get("id")] = row.get("status") or []
            try:
                for row in self._ok(api.get(f"/v2.0/cloud/thing/batch?device_ids={chunk}"), "online") or []:
                    online[row.get("id")] = bool(row.get("is_online"))
            except Exception:
                pass  # if this endpoint isn't enabled, assume devices with status are online

        devices = []
        for d in known:
            status = {s.get("code"): s.get("value") for s in statuses.get(d["id"], [])}
            code = POWER_CODES[d["category"]]
            if not isinstance(status.get(code), bool) or online.get(d["id"], True) is False:
                continue
            bright_code = "bright_value_v2" if "bright_value_v2" in status else (
                "bright_value" if "bright_value" in status else "")
            lo, hi = (10, 1000) if bright_code == "bright_value_v2" else (25, 255)
            raw = status.get(bright_code) or hi
            devices.append({
                "id": d["id"], "name": (d.get("name") or "Device").strip(), "category": d["category"],
                "icon": ICONS[d["category"]], "code": code, "on": status[code],
                "bright_code": bright_code, "bright_min": lo, "bright_max": hi,
                "brightness": int(round((raw - lo) * 100 / max(1, hi - lo))) if bright_code else -1,
            })
        self.devices = sorted(devices, key=lambda x: (x["category"] != "dd", x["name"]))

        scenes, page = [], 1
        while page <= 10:
            res = self._ok(api.get(f"/v2.0/cloud/scene/rule?page_no={page}&page_size=20"
                                   f"&space_id={self.cfg['space_id']}"), "scenes") or {}
            for s in res.get("list", []):
                if s.get("type") == "scene" and s.get("status") == "enable" and s.get("id"):
                    scenes.append({"id": s["id"], "name": (s.get("name") or "Scene").strip()})
            if not res.get("has_more"):
                break
            page += 1
        self.scenes = scenes
        self._emit()
