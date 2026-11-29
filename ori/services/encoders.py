"""The three knobs, read from the Arduino over USB serial.

The Arduino sends one event per line, e.g. "ENC1 LEFT", "ENC2 RIGHT",
"ENC3 DOWN", "ENC3 UP". This worker turns button DOWN/UP pairs into
press / long-press / combo gestures and emits them to the UI.

Gestures emitted (knob 1..3):
  turn(knob, +1/-1)
  press(knob)            short press
  hold(knob)             held 1 s
  combo()                knobs 1 and 2 held together for 3 s (power menu)
"""
import logging
import threading
import time

from PySide6.QtCore import QObject, Signal

log = logging.getLogger("encoders")
HOLD_S = 1.0
COMBO_S = 3.0


class EncoderService(QObject):
    turn = Signal(int, int)
    press = Signal(int)
    hold = Signal(int)
    combo = Signal()
    connected = Signal(bool)

    def __init__(self, port, baud):
        super().__init__()
        self.port = port
        self.baud = baud
        self._down = {}         # knob -> time pressed
        self._held = set()      # knobs whose hold already fired
        self._combo_fired = False
        threading.Thread(target=self._run, name="encoders", daemon=True).start()
        threading.Thread(target=self._watch_holds, name="encoder-holds", daemon=True).start()

    def _run(self):
        try:
            import serial
        except ImportError:
            log.warning("pyserial missing; knobs disabled")
            return
        while True:
            try:
                with serial.Serial(self.port, self.baud, timeout=1) as ser:
                    log.info("knobs connected on %s", self.port)
                    self.connected.emit(True)
                    while True:
                        line = ser.readline().decode(errors="ignore").strip().upper()
                        if line:
                            self._event(line)
            except Exception as exc:
                log.debug("serial: %s", exc)
                self.connected.emit(False)
                time.sleep(3)   # unplugged or Arduino resetting; try again

    def _event(self, line):
        parts = line.split()
        if len(parts) != 2 or not parts[0].startswith("ENC"):
            return
        try:
            knob = int(parts[0][3:])
        except ValueError:
            return
        action = parts[1]
        if action == "LEFT":
            self.turn.emit(knob, -1)
        elif action == "RIGHT":
            self.turn.emit(knob, +1)
        elif action == "DOWN":
            self._down[knob] = time.monotonic()
        elif action == "UP":
            started = self._down.pop(knob, None)
            fired = knob in self._held
            self._held.discard(knob)
            if not self._down:
                self._combo_fired = False
            if started is not None and not fired:
                self.press.emit(knob)
        elif action == "PRESS":     # some firmware sends PRESS directly
            self.press.emit(knob)

    def _watch_holds(self):
        while True:
            time.sleep(0.05)
            now = time.monotonic()
            down = dict(self._down)
            if 1 in down and 2 in down:
                if not self._combo_fired and now - max(down[1], down[2]) >= COMBO_S:
                    self._combo_fired = True
                    self._held.update({1, 2})
                    self.combo.emit()
                continue
            for knob, started in down.items():
                # knobs 1 and 2 wait a moment in case the other joins for the combo
                if knob not in self._held and now - started >= HOLD_S and knob in (2, 3):
                    self._held.add(knob)
                    self.hold.emit(knob)
