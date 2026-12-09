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
# The Pi's speakers (I2S) and the ReSpeaker (USB) run on different clocks, so the
# delay between "played" and "heard" drifts. delay_agnostic + extended_filter let
# WebRTC follow that; noise suppression and high-pass clean up what's left.
TUNING = ("webrtc.extended_filter=true webrtc.delay_agnostic=true webrtc.high_pass_filter=true "
          "webrtc.noise_suppression=true webrtc.gain_control=false webrtc.voice_detection=false")
TAG = "ori_tuned"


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


def _player_streams():
    """(id, sink name, label) for every app playing sound, leaving out the canceller's own
    streams. Uses pactl's JSON output; returns [] if that isn't available (then we do nothing)."""
    import json
    try:
        sinks = {str(x["index"]): x["name"] for x in json.loads(_pactl("-f", "json", "list", "sinks").stdout or "[]")}
        out = []
        for x in json.loads(_pactl("-f", "json", "list", "sink-inputs").stdout or "[]"):
            props = x.get("properties", {})
            label = " ".join(str(props.get(k, "")) for k in ("node.name", "media.name", "application.name")).lower()
            if any(w in label for w in ("echo", "aec", "loopback", "ori_eq", "ori music eq")) \
                    or props.get("node.virtual") == "true":
                continue
            binary = str(props.get("application.process.binary", "")).lower()
            is_ori = "paplay" in binary or "paplay" in label or "sox" in binary
            out.append((str(x["index"]), sinks.get(str(x.get("sink")), ""), props.get("application.name", "?"), is_ori))
        return out
    except Exception:
        return []


def keep_streams_on_canceller(eq=False):
    """Players that start later (Spotify, Chromium) sometimes pick the speakers directly,
    which the canceller can't hear. Move them back; with the equaliser on, music goes
    through it (it feeds the canceller) and Ori's own voice doesn't. Returns moved players."""
    moved = []
    sinks = _names("sinks")
    if SPEAKER not in sinks:
        return moved
    eq = eq and "ori_eq" in sinks
    for sid, sink, app, is_ori in _player_streams():
        want = "ori_eq" if eq and not is_ori else SPEAKER
        if sink and sink != want:
            if _pactl("move-sink-input", sid, want).returncode == 0:
                moved.append(f"{app} -> {want}")
    return moved


def duck_players(percent):
    """Turn the music itself down (not Ori's voice) while Jarvis talks over it; 100 puts it back."""
    for sid, _sink, _app, is_ori in _player_streams():
        if not is_ori:
            _pactl("set-sink-input-volume", sid, f"{int(percent)}%")


def unmute(mic=None):
    """Make sure neither the ReSpeaker nor the echo-cancelled mic is muted or at 0%."""
    for src in filter(None, [mic or _pick_mic({}), MIC]):
        _pactl("set-source-mute", src, "0")
        _pactl("set-source-volume", src, "100%")


def _last_volume():
    """The volume Ori's screen app last set (saved by the volume service)."""
    try:
        from ..core.config import STATE_DIR
        return int((STATE_DIR / "volume").read_text().strip())
    except (OSError, ValueError):
        return 0


def setup(cfg, start_volume=0):
    """Make sure echo cancellation is running and Ori's sound goes through it. Never raises.
    A newly made output starts at 100%, so it's set to start_volume (or the last volume)."""
    fresh = False
    if not cfg.get("echo_cancel", True):
        return False
    try:
        mic = speaker = None
        for _ in range(25):   # PipeWire and the USB mic can take a while after boot
            mic, speaker = _pick_mic(cfg), _pick_speaker(cfg)
            if mic and speaker:
                break
            time.sleep(1)
        # An older, untuned canceller (from the old app's script): replace it.
        for line in _pactl("list", "short", "modules").stdout.splitlines():
            if "module-echo-cancel" in line and f"sink_name={SPEAKER}" in line and TAG not in line \
                    and cfg.get("aec_tuning", True):
                _pactl("unload-module", line.split("\t")[0])
                log.info("replacing the old echo canceller with a tuned one")
                time.sleep(1)
        if MIC not in _names("sources"):
            if not (mic and speaker):
                log.warning("echo cancellation not started: mic=%s speaker=%s", mic, speaker)
                return False
            base = ["load-module", "module-echo-cancel", f"source_master={mic}", f"sink_master={speaker}",
                    "aec_method=webrtc", f"source_name={MIC}", f"sink_name={SPEAKER}"]
            res = _pactl(*base, f'aec_args="{TUNING}"', f"source_properties=ori.tag={TAG}", timeout=15) \
                if cfg.get("aec_tuning", True) else None
            if res is None or res.returncode:
                if res is not None:
                    log.info("tuned echo canceller refused (%s); using the plain one", (res.stderr or res.stdout).strip())
                res = _pactl(*base, timeout=15)
            if res.returncode:
                log.warning("echo cancellation failed to load: %s", (res.stderr or res.stdout).strip())
                return False
            log.info("echo cancellation on: %s + %s", mic, speaker)
            fresh = True
        # Everything Ori plays must go through the canceller, or it can't remove it.
        _pactl("set-default-sink", SPEAKER)
        if mic:
            _pactl("set-default-source", MIC)
        unmute(mic)
        moved = keep_streams_on_canceller()
        if moved:
            log.info("moved onto the echo canceller: %s", ", ".join(moved))
        if speaker:
            # Ori's volume control turns ori_aec_speaker up and down; keep the real
            # speakers underneath at full so 100% in Ori really is loud.
            _pactl("set-sink-volume", speaker, "100%")
        if fresh:
            level = _last_volume() or int(start_volume or 0)
            if level > 0:
                _pactl("set-sink-volume", SPEAKER, f"{level}%")
                log.info("volume set to %d%%", level)
        return True
    except Exception as exc:
        log.warning("echo cancellation setup failed: %s", exc)
        return False
