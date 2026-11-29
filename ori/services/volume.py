"""System volume through PipeWire's wpctl, on a worker thread.

Fast knob turns are coalesced: only the latest target is applied, so the UI
never waits on a subprocess (the old app ran wpctl on the UI thread).
"""
import logging
import re
import subprocess
import threading

from PySide6.QtCore import QObject, Signal

log = logging.getLogger("volume")
SINK = "@DEFAULT_AUDIO_SINK@"


class VolumeService(QObject):
    changed = Signal(int, bool)   # percent, muted

    def __init__(self, max_percent=100):
        super().__init__()
        self.max = max_percent
        self.level = self._read()
        self.muted = False
        self._target = None
        self._cv = threading.Condition()
        threading.Thread(target=self._run, name="volume", daemon=True).start()

    def _read(self):
        try:
            out = subprocess.run(["wpctl", "get-volume", SINK], capture_output=True, text=True, timeout=3).stdout
            m = re.search(r"([\d.]+)", out)
            return int(round(float(m.group(1)) * 100)) if m else 50
        except Exception:
            return 50

    def step(self, delta):
        return self.set(self.level + int(delta))

    def set(self, percent):
        self.level = max(0, min(self.max, int(percent)))
        self.muted = False
        self.changed.emit(self.level, False)
        with self._cv:
            self._target = self.level
            self._cv.notify()
        return f"Volume {self.level}."

    def toggle_mute(self):
        self.muted = not self.muted
        subprocess.Popen(["wpctl", "set-mute", SINK, "1" if self.muted else "0"])
        self.changed.emit(self.level, self.muted)

    def _run(self):
        while True:
            with self._cv:
                while self._target is None:
                    self._cv.wait()
                target, self._target = self._target, None
            try:
                subprocess.run(["wpctl", "set-volume", SINK, f"{target / 100:.2f}"], timeout=3, check=False)
                try:   # remembered, so a rebuilt output (voice service restart) comes back at this level
                    from ..core.config import STATE_DIR
                    STATE_DIR.mkdir(parents=True, exist_ok=True)
                    (STATE_DIR / "volume").write_text(str(int(target)))
                except OSError:
                    pass
            except Exception as exc:
                log.warning("set volume failed: %s", exc)
