"""Echo cancellation, so Ori can hear you over its own music.

PipeWire's echo canceller takes everything played through the `ori_aec_speaker`
output and removes it from the `ori_aec_mic` input. That only works if Ori's
sound (Spotify, its voice, videos) goes through `ori_aec_speaker`, so this also
makes it the default output and moves anything already playing onto it.

Runs each time the voice service starts. Replaces ~/AIClock/ori-aec-start.sh.
"""
import logging
import subprocess
import time

log = logging.getLogger("aec")
MIC, SPEAKER = "ori_aec_mic", "ori_aec_speaker"


def _pactl(*args, timeout=5):
    return subprocess.run(["pactl", *args], capture_output=True, text=True, timeout=timeout)


def _names(kind):
    out = _pactl("list", "short", kind).stdout
    return [line.split("\t")[1] for line in out.splitlines() if "\t" in line]


def _pick_mic(cfg):
    want = cfg.get("aec_mic", "")
    mics = [m for m in _names("sources") if ".monitor" not in m and m != MIC]
    if want and want in mics:
        return want
    return next((m for m in mics if "respeaker" in m.lower() or "seeed" in m.lower()), None)


def _pick_speaker(cfg):
    want = cfg.get("aec_speaker", "")
    sinks = [s for s in _names("sinks") if s != SPEAKER]
    if want and want in sinks:
        return want
    # The Pi's own speakers (I2S amp), never the ReSpeaker's headphone jack or HDMI.
    good = [s for s in sinks if not any(x in s.lower() for x in ("respeaker", "seeed", "hdmi", "usb"))]
    return next((s for s in good if "platform-soc" in s), good[0] if good else None)


def setup(cfg):
    """Make sure echo cancellation is running and Ori's sound goes through it. Never raises."""
    if not cfg.get("echo_cancel", True):
        return False
    try:
        mic = speaker = None
        for _ in range(25):   # PipeWire and the USB mic can take a while after boot
            mic, speaker = _pick_mic(cfg), _pick_speaker(cfg)
            if mic and speaker:
                break
            time.sleep(1)
        if MIC not in _names("sources"):
            if not (mic and speaker):
                log.warning("echo cancellation not started: mic=%s speaker=%s", mic, speaker)
                return False
            res = _pactl("load-module", "module-echo-cancel", f"source_master={mic}", f"sink_master={speaker}",
                         "aec_method=webrtc", f"source_name={MIC}", f"sink_name={SPEAKER}", timeout=15)
            if res.returncode:
                log.warning("echo cancellation failed to load: %s", (res.stderr or res.stdout).strip())
                return False
            log.info("echo cancellation on: %s + %s", mic, speaker)
        # Everything Ori plays must go through the canceller, or it can't remove it.
        _pactl("set-default-sink", SPEAKER)
        if mic:
            _pactl("set-default-source", MIC)
        for line in _pactl("list", "short", "sink-inputs").stdout.splitlines():
            sid = line.split("\t")[0]
            if sid.isdigit():
                _pactl("move-sink-input", sid, SPEAKER)
        if speaker:
            # Ori's volume control turns ori_aec_speaker up and down; keep the real
            # speakers underneath at full so 100% in Ori really is loud.
            _pactl("set-sink-volume", speaker, "100%")
        return True
    except Exception as exc:
        log.warning("echo cancellation setup failed: %s", exc)
        return False
