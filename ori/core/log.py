"""Rotating log. Quiet by default; set [logging] debug = true for detail."""
import logging
from logging.handlers import RotatingFileHandler

from .config import STATE_DIR


def setup(name, debug=False):
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    root = logging.getLogger()
    root.setLevel(logging.DEBUG if debug else logging.INFO)
    fmt = logging.Formatter("%(asctime)s %(levelname).1s %(name)s: %(message)s", "%m-%d %H:%M:%S")
    file_handler = RotatingFileHandler(STATE_DIR / f"{name}.log", maxBytes=2_000_000, backupCount=3)
    file_handler.setFormatter(fmt)
    console = logging.StreamHandler()
    console.setFormatter(fmt)
    root.handlers[:] = [file_handler, console]
    # Libraries that are very chatty at INFO.
    for noisy in ("urllib3", "spotipy", "googleapiclient", "google_auth_httplib2", "tuya_iot"):
        logging.getLogger(noisy).setLevel(logging.WARNING)
    return logging.getLogger(name)


class RepeatFilter:
    """Log the same failure once, then only every `every` seconds, so a dead
    network doesn't write a million identical lines like the old log did."""

    def __init__(self, logger, every=300):
        import time
        self._time = time
        self.logger = logger
        self.every = every
        self.last = {}

    def warn(self, key, message):
        now = self._time.monotonic()
        if now - self.last.get(key, -1e9) >= self.every:
            self.last[key] = now
            self.logger.warning(message)

    def clear(self, key):
        self.last.pop(key, None)
