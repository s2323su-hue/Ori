"""Bass-heavy equaliser for music.

A small PipeWire filter-chain (run as its own `pipewire -c` process) makes an
output called `ori_eq`. Music players (Spotify, Chromium) are routed through it;
it feeds `ori_aec_speaker`, so echo cancellation still hears the music, and
Ori's own voice skips it and stays clear.

  bass    boost below ~100 Hz in dB (0 = off)
  The whole signal is turned down a little first ("preamp") so the boost
  doesn't clip on the small speakers.
"""
import logging
import subprocess
import time

from ..core.config import STATE_DIR

log = logging.getLogger("eq")
SINK = "ori_eq"
CONF = STATE_DIR / "ori-eq.conf"
SAVED = STATE_DIR / "eq_bass"


def _conf(bass, treble, target):
    pre = -max(0.0, bass * 0.55)   # headroom for the boost
    return f"""# Made by Ori (ori/voice/eq.py); rewritten on every start.
context.properties = {{ log.level = 0 }}
context.spa-libs = {{
    audio.convert.* = audioconvert/libspa-audioconvert
    support.*       = support/libspa-support
}}
context.modules = [
    {{ name = libpipewire-module-rt args = {{ nice.level = -11 }} flags = [ ifexists nofail ] }}
    {{ name = libpipewire-module-protocol-native }}
    {{ name = libpipewire-module-client-node }}
    {{ name = libpipewire-module-adapter }}
    {{ name = libpipewire-module-filter-chain
        args = {{
            node.description = "Ori music EQ"
            media.name       = "Ori music EQ"
            filter.graph = {{
                nodes = [
                    {{ type = builtin name = preamp label = bq_highshelf control = {{ "Freq" = 10.0 "Q" = 0.7 "Gain" = {pre:.1f} }} }}
                    {{ type = builtin name = bass   label = bq_lowshelf  control = {{ "Freq" = 110.0 "Q" = 0.7 "Gain" = {bass:.1f} }} }}
                    {{ type = builtin name = punch  label = bq_peaking   control = {{ "Freq" = 60.0 "Q" = 1.1 "Gain" = {bass * 0.3:.1f} }} }}
                    {{ type = builtin name = treble label = bq_highshelf control = {{ "Freq" = 7000.0 "Q" = 0.7 "Gain" = {treble:.1f} }} }}
                ]
                links = [
                    {{ output = "preamp:Out" input = "bass:In" }}
                    {{ output = "bass:Out"   input = "punch:In" }}
                    {{ output = "punch:Out"  input = "treble:In" }}
                ]
            }}
            audio.channels = 2
            audio.position = [ FL FR ]
            capture.props = {{
                node.name   = "{SINK}"
                media.class = Audio/Sink
            }}
            playback.props = {{
                node.name     = "{SINK}.output"
                node.passive  = true
                target.object = "{target}"
            }}
        }}
    }}
]
"""


class Equaliser:
    def __init__(self, cfg, target="ori_aec_speaker"):
        self.cfg = cfg
        self.target = target
        self.proc = None
        self.bass = self._saved(float(cfg.get("eq_bass", 8)))

    @staticmethod
    def _saved(default):
        try:
            return float(SAVED.read_text().strip())
        except (OSError, ValueError):
            return default

    @property
    def on(self):
        return self.proc is not None and self.proc.poll() is None

    def start(self):
        self.stop()
        if self.bass <= 0 or not self.cfg.get("eq", True):
            return False
        try:
            STATE_DIR.mkdir(parents=True, exist_ok=True)
            CONF.write_text(_conf(self.bass, float(self.cfg.get("eq_treble", 1.5)), self.target))
            logf = open(STATE_DIR / "ori-eq.log", "wb")
            self.proc = subprocess.Popen(["pipewire", "-c", str(CONF)], stdout=logf, stderr=logf)
            for _ in range(20):   # wait for the ori_eq output to appear
                time.sleep(0.15)
                if self.proc.poll() is not None:
                    err = (STATE_DIR / "ori-eq.log").read_text(errors="replace")[-300:]
                    log.warning("equaliser didn't start: %s", err.strip() or "pipewire exited")
                    self.proc = None
                    return False
                out = subprocess.run(["pactl", "list", "short", "sinks"], capture_output=True, text=True, timeout=3).stdout
                if f"\t{SINK}\t" in out:
                    log.info("equaliser on: bass +%.0f dB", self.bass)
                    return True
            log.warning("equaliser started but its output didn't appear")
            return True
        except Exception as exc:
            log.warning("equaliser failed: %s", exc)
            self.proc = None
            return False

    def stop(self):
        if self.proc is not None:
            self.proc.terminate()
            try:
                self.proc.wait(3)
            except Exception:
                self.proc.kill()
            self.proc = None

    def set_bass(self, db):
        self.bass = max(0.0, min(14.0, float(db)))
        try:
            SAVED.write_text(str(self.bass))
        except OSError:
            pass
        if self.bass <= 0:
            self.stop()
            return "Bass boost off."
        self.start()
        return f"Bass boost at {self.bass:.0f}."

    def handle(self, action, amount=None):
        if action == "off":
            return self.set_bass(0)
        if action == "on":
            return self.set_bass(amount or (self.bass if self.bass > 0 else float(self.cfg.get("eq_bass", 8))))
        if action == "more":
            return self.set_bass((self.bass or 4) + 3)
        if action == "less":
            return self.set_bass(self.bass - 3)
        if action == "set" and amount is not None:
            return self.set_bass(amount)
        return ""
