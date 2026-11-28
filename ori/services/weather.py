"""Weather from open-meteo (no key needed). Refreshes every 15 minutes."""
import json
import logging
import threading
import urllib.parse
import urllib.request

from PySide6.QtCore import QObject, Signal

log = logging.getLogger("weather")

# WMO weather codes -> (label, icon name used by QML)
CODES = {
    0: ("Clear", "sun"), 1: ("Mostly clear", "sun"), 2: ("Partly cloudy", "cloud-sun"),
    3: ("Cloudy", "cloud"), 45: ("Fog", "fog"), 48: ("Fog", "fog"),
    51: ("Drizzle", "rain"), 53: ("Drizzle", "rain"), 55: ("Drizzle", "rain"),
    61: ("Light rain", "rain"), 63: ("Rain", "rain"), 65: ("Heavy rain", "rain"),
    80: ("Showers", "rain"), 81: ("Showers", "rain"), 82: ("Heavy showers", "rain"),
    95: ("Thunderstorm", "storm"), 96: ("Thunderstorm", "storm"), 99: ("Thunderstorm", "storm"),
}


class WeatherService(QObject):
    changed = Signal(dict)

    def __init__(self, location, net):
        super().__init__()
        self.loc = location
        self.net = net
        self.current = {}
        threading.Thread(target=self._run, name="weather", daemon=True).start()

    def describe(self):
        c = self.current
        if not c:
            return "I don't have the weather yet."
        return (f"It's {c['temp']} degrees and {c['label'].lower()} in {self.loc['name']}. "
                f"High of {c['high']}, low of {c['low']}, {c['rain']} percent chance of rain.")

    def _run(self):
        stop = threading.Event()
        while True:
            if self.net.wait_online(60):
                try:
                    self._fetch()
                except Exception as exc:
                    log.warning("weather failed: %s", exc)
                    stop.wait(120)
                    continue
            stop.wait(900)

    def _fetch(self):
        q = urllib.parse.urlencode({
            "latitude": self.loc["lat"], "longitude": self.loc["lon"], "timezone": self.loc["timezone"],
            "current": "temperature_2m,weather_code,is_day",
            "daily": "temperature_2m_max,temperature_2m_min,precipitation_probability_max",
            "forecast_days": 1,
        })
        with urllib.request.urlopen("https://api.open-meteo.com/v1/forecast?" + q, timeout=10) as r:
            data = json.loads(r.read())
        cur, day = data["current"], data["daily"]
        label, icon = CODES.get(int(cur["weather_code"]), ("", "cloud"))
        if icon == "sun" and not cur.get("is_day", 1):
            icon = "moon"
        self.current = {
            "temp": round(cur["temperature_2m"]), "label": label, "icon": icon,
            "high": round(day["temperature_2m_max"][0]), "low": round(day["temperature_2m_min"][0]),
            "rain": int(day["precipitation_probability_max"][0] or 0),
        }
        self.changed.emit(dict(self.current))
