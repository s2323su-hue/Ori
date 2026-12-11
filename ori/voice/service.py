"""Ori voice service. Runs separately from the display:  python3 -m ori.voice.service

  wake word ("hey Ori") or long-press knob 3
    -> record until you stop talking (not a fixed 5 s)
    -> Whisper (kept loaded)
    -> fast keyword commands -> display app over the local socket
    -> otherwise, if enabled, a short answer from the local AI (Ollama)
    -> Piper voice (kept loaded) -> speaker

Turn the AI fallback off with [voice] use_ai_fallback = false; commands keep working.
"""
import contextlib
import json
import re
import logging
import math
import queue
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
import wave

import numpy as np
from array import array
from collections import deque
from pathlib import Path

from ..core import config, log as logsetup
from ..core.commands import Dispatcher
from ..core.ipc import IPCClient, IPCServer
from . import intents

RATE = 16000
FRAME = 1280                 # 80 ms, what openWakeWord expects
log = logging.getLogger("voice")
HERE = Path(__file__).resolve().parent.parent
ROUTER_PROMPT = """You are the brain of Ori, a small smart speaker with a screen. For every message, first decide which ONE of Ori's skills fits best, then fill in its fields. Reply with ONE line of JSON, "skill" first, nothing else.

Skills:
music_play {"query": text, "kind": "song"|"artist"|"album"|"playlist"|"liked"} - play anything on Spotify; moods/genres/activities = kind "playlist"
music_control {"action": "pause"|"resume"|"next"|"previous"|"shuffle_on"|"shuffle_off"}
what_song - what's playing now
wardrobe {"vibe": text} - pick an outfit from the user's wardrobe ("what should I wear", "dress me for a date")
wardrobe_check - whether the outfit on the wardrobe board goes together ("does this match?")
briefing - a summary of the user's day (morning briefing, "how does my day look")
bus_watch {"place": text or ""} - tell the user when it's time to leave for the bus
dj {"mood": text or ""} - Jarvis DJs: plays a set and talks between songs (DJ, "be my DJ", "DJ something upbeat")
volume {"level": 0-100} or {"change": "up"|"down"|"mute"}
calendar {"day": "today"|"tomorrow"|"monday".."sunday"} - plans, schedule, events, meetings, free or busy
tasks_read - to-do list, homework, what needs doing
task_add {"name": text, "day": "today"|"tomorrow"|""} - remember to do something
task_done {"name": text} - finished something on the list
alarm_set {"time": "HH:MM" 24h, "music": "" or "liked" or a playlist/artist/mood to wake up to} | alarm_next | alarm_stop
timer {"minutes": number}
weather | time | date
lights {"on": true|false} | device {"name": text, "on": true|false} | scene {"name": text}
watch {"app": "youtube"|"netflix"|"disney plus"} | close_app
show_page {"page": "clock"|"music"|"lyrics"|"rooms"|"buses"|"watch"|"calendar"|"tasks"|"alarms"|"focus"|"wardrobe"}
focus {"action": "start"|"stop"|"break"|"garden"}
screen {"mode": "dark"|"light"|"night"|"day"|"glass"|"bubble"} - glass = Liquid Glass theme, bubble = the original theme
bass {"change": "more"|"less"|"on"|"off"} - the music equaliser
chat {"say": one short, warm sentence} - ONLY for general questions and small talk none of the skills above can answer

Never make up the user's plans, tasks, alarms or music: use the skill. Use what you know about the user and earlier conversations (below) to answer questions like "what did we talk about yesterday" or "when is my exam". If they want a song idea, pick a real one and use music_play.
Examples:
what's my plan for tomorrow -> {"skill": "calendar", "day": "tomorrow"}
am I doing anything on friday -> {"skill": "calendar", "day": "friday"}
i need to focus -> {"skill": "music_play", "query": "deep focus", "kind": "playlist"}
put something on for my run -> {"skill": "music_play", "query": "running", "kind": "playlist"}
recommend me a song -> {"skill": "music_play", "query": "Sunflower Post Malone", "kind": "song"}
this song is boring -> {"skill": "music_control", "action": "next"}
it's way too loud -> {"skill": "volume", "change": "down"}
do i have homework -> {"skill": "tasks_read"}
don't let me forget to buy milk tomorrow -> {"skill": "task_add", "name": "Buy milk", "day": "tomorrow"}
i handed in the essay -> {"skill": "task_done", "name": "essay"}
get me up at quarter to seven -> {"skill": "alarm_set", "time": "06:45"}
do i need an umbrella -> {"skill": "weather"}
i'm bored -> {"skill": "watch", "app": "youtube"}
it's bedtime -> {"skill": "screen", "mode": "night"}
how far is the moon -> {"skill": "chat", "say": "About 384,000 kilometres away."}"""

SYSTEM_PROMPT = (
    "You are Ori, a small, warm desk speaker made by Softline Studios. You are talking out loud, "
    "so answer in one short, friendly sentence (two at most). No lists, no markdown, no emoji. "
    "If you don't know something current (news, prices), say so briefly."
)


def openai_key(cfg):
    """OPENAI_API_KEY from the environment, keys/openai.env, or the old app's .env."""
    import os
    from ..core.config import read_env_file, KEYS_DIR, LEGACY
    if os.environ.get("OPENAI_API_KEY"):
        return os.environ["OPENAI_API_KEY"]
    for f in (cfg.get("openai_env_file") or "", KEYS_DIR / "openai.env", KEYS_DIR / "spotify.env", LEGACY / ".env"):
        if not f:
            continue
        env = read_env_file(f)
        for k in ("OPENAI_API_KEY", "OPENAI_KEY", "CHATGPT_API_KEY", "OPENAI_TOKEN"):
            if env.get(k):
                return env[k]
    return ""


class Mic:
    """One long-running parec stream shared by wake word and recording."""

    def __init__(self, source):
        self.wanted = source
        self.source = self._pick(source)
        self.proc = None
        self.frames = queue.Queue(maxsize=200)
        threading.Thread(target=self._run, name="mic", daemon=True).start()

    @staticmethod
    def _pick(source):
        """Use the echo-cancelled mic if it exists, otherwise the default mic."""
        try:
            listing = subprocess.run(["pactl", "list", "short", "sources"], capture_output=True, text=True, timeout=5).stdout
            if source in listing:
                return source
            mics = [l.split("\t")[1] for l in listing.splitlines() if "\t" in l and ".monitor" not in l]
            log.warning("mic source %s not found (is echo cancellation loaded?); mics seen: %s; using default mic",
                        source, ", ".join(mics) or "none")
        except Exception:
            pass
        return "@DEFAULT_SOURCE@"

    def restart(self):
        """Pick the mic again (echo cancellation may have been rebuilt) and reopen the stream."""
        self.source = self._pick(self.wanted)
        log.info("reopening the mic: %s", self.source)
        p = self.proc
        if p and p.poll() is None:
            p.terminate()

    def _run(self):
        while True:
            cmd = ["parec", f"--device={self.source}", "--raw", "--format=s16le", f"--rate={RATE}", "--channels=1",
                   "--latency-msec=40"]
            try:
                proc = self.proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, bufsize=0)
                need = FRAME * 2
                while True:
                    buf = b""
                    while len(buf) < need:
                        chunk = proc.stdout.read(need - len(buf))
                        if not chunk:
                            raise EOFError
                        buf += chunk
                    try:
                        self.frames.put_nowait(buf)
                    except queue.Full:
                        self.frames.get_nowait()   # drop oldest; never block the mic
                        self.frames.put_nowait(buf)
            except Exception as exc:
                log.warning("mic stream ended (%s); restarting", exc)
                time.sleep(2)

    def read(self, timeout=1.0):
        return self.frames.get(timeout=timeout)

    def flush(self):
        while not self.frames.empty():
            try:
                self.frames.get_nowait()
            except queue.Empty:
                break


def rms(frame):
    a = array("h")
    a.frombytes(frame)
    return math.sqrt(sum(x * x for x in a) / len(a)) if a else 0.0


class Voice:
    def __init__(self, cfg):
        self.cfg = cfg
        self.ui = IPCClient(config.SOCKET_PATH, timeout=10)
        self.talk_now = threading.Event()
        self.cancelled = threading.Event()
        self.player = None
        self.history = deque(maxlen=4)   # (old; kept for compatibility)
        from .memory import Memory
        self.memory = Memory(self.cfg.get("memory", {}) if isinstance(self.cfg.get("memory"), dict) else {})
        def _diary_loop():
            while True:
                time.sleep(600)
                try:
                    self.memory.new_session_if_idle(self._complete)
                except Exception as exc:
                    log.info("memory check failed: %s", exc)
        threading.Thread(target=_diary_loop, name="memory", daemon=True).start()
        self._ai_shape = 0                 # which request shape the server accepted last time
        self.last_chat = 0.0
        self.noise = deque(maxlen=40)          # last ~3 s of mic levels
        self.room = deque(maxlen=750)          # last ~60 s, to learn how quiet the room usually is
        self._ran_long = False
        self.own_audio = False                 # Ori is playing music or a video itself
        self.own_audio_at_wake = False
        self._last_threshold = 0.0
        self.busy = False                      # in a conversation: the DJ waits
        self.dj_talking = False                # Jarvis is talking over the music
        self.dj_active = False
        threading.Thread(target=self._watch_audio, name="audio-state", daemon=True).start()

        log.info("loading models…")
        self.mic = Mic(cfg["mic_source"])
        self.wake = self._load_wake()
        from faster_whisper import WhisperModel
        self.whisper = WhisperModel(cfg["whisper_model"], device="cpu", compute_type="int8")
        self.tts = Speaker(cfg)
        from .speaker_id import VoiceID
        self.vid = VoiceID(cfg)
        from .eq import Equaliser
        self.eq = Equaliser(cfg)
        self.eq.start()
        log.info("ready")
        threading.Thread(target=self._dj_loop, name="dj", daemon=True).start()

        # Little socket so the display can say "talk now" / "cancel".
        d = Dispatcher()
        d.register("talk", lambda: self.talk_now.set() or "")
        d.register("cancel", self.cancel)
        # The display asks Jarvis to speak up: a bus nudge, or the briefing after a wake-up alarm.
        d.register("say", lambda text: threading.Thread(target=self._announce, args=(str(text),), daemon=True).start() or "")
        d.register("briefing", lambda: threading.Thread(target=self._auto_briefing, daemon=True).start() or "")
        # The Music page's Jarvis DJ button: start the set and say the opening line.
        d.register("dj", lambda mood="": threading.Thread(target=self._dj_touch, args=(str(mood),), daemon=True).start() or "")
        # The display app's AI requests (the wardrobe stylist, naming a photo of a piece of clothing):
        # one AI path for all of Ori. Only ChatGPT can look at pictures.
        d.register("ai", lambda messages, vision=False: {"ok": True, "say": "", "text": (
            self._ask_openai(messages, timeout=30) if vision else self._complete_slow(messages))})
        IPCServer(config.RUNTIME_DIR / "ori-voice.sock", d, lambda e: None).start()

    def _watch_audio(self):
        from . import aec
        n = 0
        while True:
            try:
                r = self.ui.command("audio.state")
                self.own_audio = bool(r.get("music") or r.get("video"))
            except Exception:
                self.own_audio = False
            n += 1
            if self.cfg.get("echo_cancel", True) and (n % 5 == 0 or self.own_audio and n % 2 == 0):
                if self.eq.bass > 0 and not self.eq.on and n % 30 == 0:
                    self.eq.start()   # it stopped (PipeWire restarted?): bring it back
                moved = aec.keep_streams_on_canceller(eq=self.eq.on)
                if moved:
                    log.info("moved %s onto the echo canceller so Ori can hear over it", ", ".join(moved))
            time.sleep(2)

    def _wake_path(self):
        """wake_word = "hey_ori" uses your own model; anything else is one of openWakeWord's
        ready-made ones ("hey_jarvis", "alexa", "hey_mycroft"), downloaded the first time."""
        word = str(self.cfg.get("wake_word", "hey_ori")).strip().lower().replace(" ", "_")
        if word in ("", "hey_ori", "ori"):
            return Path(self.cfg["wake_model"])
        import openwakeword
        folder = Path(openwakeword.__file__).parent / "resources" / "models"
        found = sorted(folder.glob(word + "_v*.onnx"))
        if not found:
            log.info("downloading the %s wake word…", word)
            try:
                from openwakeword.utils import download_models
                download_models(model_names=[word])
            except Exception as exc:
                log.warning("couldn't download %s (%s); using Hey Ori", word, exc)
                return Path(self.cfg["wake_model"])
            found = sorted(folder.glob(word + "_v*.onnx"))
        if not found:
            log.warning("no wake word called %s; using Hey Ori", word)
            return Path(self.cfg["wake_model"])
        log.info("wake word: %s", found[-1].name)
        return found[-1]

    def _load_wake(self):
        path = self._wake_path()
        if not path.exists():
            log.warning("wake model %s not found; only knob 3 will start listening", path)
            return None
        from openwakeword.model import Model
        vad = float(self.cfg.get("wake_vad", 0.5))
        speex = bool(self.cfg.get("wake_noise_suppression", True))
        # openWakeWord changed its argument names between versions (0.4: wakeword_model_paths,
        # 0.6: wakeword_models + inference_framework), so try the richest setup first and
        # step down until one loads. Voice check and noise suppression are extras.
        extras = []
        if vad > 0 and speex:
            extras.append(({"vad_threshold": vad, "enable_speex_noise_suppression": True}, "voice check + noise suppression"))
        if vad > 0:
            extras.append(({"vad_threshold": vad}, "voice check"))
        if speex:
            extras.append(({"enable_speex_noise_suppression": True}, "noise suppression"))
        extras.append(({}, "basic"))
        names = [{"wakeword_models": [str(path)], "inference_framework": "onnx"},
                 {"wakeword_models": [str(path)]},
                 {"wakeword_model_paths": [str(path)]}]
        last = None
        for extra, label in extras:
            for base in names:
                try:
                    model = Model(**base, **extra)
                    log.info("wake word loaded (%s)", label)
                    return model
                except Exception as exc:
                    last = exc
        log.warning("wake word failed to load: %s", last)
        return None

    # ---------- state to the display ----------
    def state(self, state, **extra):
        self.ui.event(state=state, **extra)

    def cancel(self):
        self.cancelled.set()
        self.tts.stop()
        return ""

    # ---------- main loop ----------
    def run(self):
        base = float(self.cfg["wake_threshold"])
        need = max(1, int(self.cfg.get("wake_frames", 2)))
        boost = float(self.cfg.get("busy_room_boost", 0.2))
        threshold, hits, busy_was, frame_no, silent_minutes = base, 0, False, 0, 0
        log.info("listening on mic source: %s", self.mic.source)
        # once a minute, say how loud the mic is and how close it came to "Hey Ori",
        # so a dead or wrong microphone shows up in the log
        report_at, loudest, best = time.monotonic() + 60, 0.0, 0.0
        while True:
            if time.monotonic() >= report_at:
                if loudest < 30:
                    log.warning("mic is silent (loudest %.0f). Is the ReSpeaker plugged in? "
                                "Check: pactl list short sources", loudest)
                    silent_minutes += 1
                    from . import aec
                    aec.unmute()
                    if silent_minutes in (2, 10):   # still silent: rebuild echo cancellation and reopen the mic
                        log.warning("mic still silent; resetting echo cancellation and the mic stream")
                        aec.setup(self.cfg)
                        self.mic.restart()
                else:
                    silent_minutes = 0
                    log.info("listening: loudest sound %.0f, best wake score %.2f (needs %.2f)",
                             loudest, best, threshold)
                report_at, loudest, best = time.monotonic() + 60, 0.0, 0.0
            if self.talk_now.is_set():
                self.talk_now.clear()
                self.converse(manual=True)   # you pressed the knob, so it's you: no voice check
                continue
            try:
                frame = self.mic.read(0.5)
            except queue.Empty:
                continue
            level = rms(frame)
            self.noise.append(level)
            self.room.append(level)
            loudest = max(loudest, level)
            if self.wake is None:
                continue
            # Busy room (TV, music, a video): the last 3 s are much louder than the room
            # usually is, so "Hey Ori" has to be clearer to count.
            frame_no += 1
            if len(self.room) > 100 and frame_no % 12 == 0:   # about once a second
                quiet = sorted(self.room)[len(self.room) // 10]
                now_level = sorted(self.noise)[len(self.noise) // 2]
                busy = now_level > max(3 * quiet, 150)
                if self.own_audio:
                    # The loud sound is Ori's own music, which echo cancellation removes from
                    # the mic, so be a little MORE sensitive, not less.
                    busy = "own"
                    threshold = float(self.cfg.get("wake_threshold_music", 0.35))
                else:
                    threshold = min(0.95, base + boost) if busy else base
                if busy != busy_was:
                    log.info("%s: wake word needs %.2f",
                             {"own": "Ori is playing", True: "room busy", False: "room quiet"}[busy], threshold)
                    busy_was = busy
            scores = self.wake.predict(np.frombuffer(frame, dtype=np.int16))
            score = max(scores.values()) if scores else 0.0
            best = max(best, score)
            # A real "Hey Ori" scores high for a few frames in a row; a word on the TV
            # that only sounds a bit like it usually blips for one.
            hits = hits + 1 if score >= threshold and not self.dj_talking else 0
            if hits >= (1 if self.own_audio else need):
                log.info("wake word (%.2f, %d frames)", score, hits)
                self.own_audio_at_wake = self.own_audio
                hits = 0
                self.wake.reset()
                self.converse()

    def converse(self, manual=False):
        """One exchange, plus follow-ups while Ori is asking you something."""
        follow_up = False
        self.busy = True
        try:
            self._converse(manual)
        finally:
            self.busy = False

    def _converse(self, manual):
        follow_up = False
        for _ in range(4):
            self.cancelled.clear()
            self.state("listening")
            self.tts.earcon("listen")
            audio = self.record(
                initial_timeout=float(self.cfg.get("listen_wait", 8.0)) * (0.7 if follow_up else 1.0),
                silence_s=float(self.cfg.get("end_pause", 1.6)),
                max_s=float(self.cfg.get("listen_max", 15.0)))
            if self.cancelled.is_set() or not audio:
                if not audio and not self.cancelled.is_set():
                    log.info("didn't hear you start talking (needed level %.0f)", self._last_threshold)
                break
            if not manual and self.vid.enrolled and self.vid.is_you(audio) is False:
                log.info("ignored: not your voice")
                break
            self.state("thinking")
            text = self.transcribe(audio)
            log.info("heard: %r", text)
            if re.search(r"\b(learn|remember|train|recogni[sz]e|know|save) (my|me by my|to my) voice|voice training", text, re.I):
                self.enroll()
                break
            if re.search(r"\b(forget|delete|reset|stop recogni[sz]ing) my voice", text, re.I):
                self.vid.forget()
                self.tts.say(self._address("Okay, I've forgotten your voice. Anyone can talk to me again."))
                break
            if not text:
                log.info("heard nothing clear; stopped listening")
                break
            if not follow_up and self._sounds_like_background(text):
                log.info("ignored: sounded like a TV or song, not someone talking to Ori")
                break
            reply, keep_listening = self.respond(text)
            if self.cancelled.is_set():
                break
            if reply:
                self.memory.add_turn(text, reply)
            reply = self._address(reply)
            if reply:
                self.state("speaking", heard=text, reply=reply)
                with self._ducked():
                    self.tts.say(reply)
            if not keep_listening or self.cancelled.is_set():
                break
            follow_up = True
        self.mic.flush()
        if self.wake is not None:
            self.wake.reset()
        self.state("idle")

    ENROL_PROMPTS = [
        "Tell me what you did today.",
        "Now tell me about your favourite song.",
        "Say what you'd like for dinner tonight.",
        "Tell me what's on your mind.",
        "Last one. Say the alphabet, or count to ten.",
    ]

    def enroll(self):
        """'Learn my voice': five short recordings make your voiceprint."""
        if not self.vid.available:
            self.tts.say("I can't learn voices yet. The voice recognition add-on isn't installed.")
            return
        self.tts.say("Sure. After each chime, talk normally for a few seconds. Five times.")
        clips = []
        for prompt in self.ENROL_PROMPTS:
            if self.cancelled.is_set():
                return
            self.state("speaking", heard="", reply=prompt)
            self.tts.say(prompt)
            self.state("listening")
            self.tts.earcon("listen")
            clip = self.record(initial_timeout=8.0, silence_s=1.4, max_s=8.0)
            if clip:
                clips.append(clip)
        if self.vid.save(clips):
            self.tts.say(self._address("Got it. From now on I'll only listen to you. Hold the third knob to talk "
                                       "if I ever miss you."))
        else:
            self.tts.say("I didn't hear enough to learn your voice. Let's try again later.")

    # ---------- listening ----------
    def _address(self, reply):
        """With call_me = "sir": "Playing your chill playlist, sir." now and then."""
        name = str(self.cfg.get("call_me") or "").strip()
        if not name or not reply or name.lower() in reply.lower() or reply.endswith("?"):
            return reply
        import random
        if random.random() < 0.4 and reply[-1] in ".!":
            return f"{reply[:-1]}, {name}{reply[-1]}"
        return reply

    def _sounds_like_background(self, text):
        """After a false wake-up, don't answer the TV. A command is fine however it was heard;
        otherwise a recording that never paused, or a long run-on sentence, is background."""
        if not self.cfg.get("ignore_background", True) or intents.match(text) or self.own_audio_at_wake:
            return False   # with Ori's own music on, a long recording is the music, not a TV
        return self._ran_long or len(text.split()) > 22

    def record(self, initial_timeout=6.0, silence_s=0.9, max_s=12.0):
        self.mic.flush()
        # Ori's own music is being paused right now: for the first moment the mic still
        # hears the song, so don't let that count as you talking.
        grace = float(self.cfg.get("music_fade_s", 1.0)) if self.own_audio_at_wake else 0.0
        self._ran_long = False
        # How loud counts as "you talking": a few times the quiet room. Use the quieter
        # part of the last few seconds (not loud music), and never demand a shout.
        floor = sorted(self.noise)[len(self.noise) // 5] if self.noise else 200
        cap = float(self.cfg.get("speech_level_max", 1800))
        threshold = min(cap, max(450.0, floor * 3.5))
        pre = deque(maxlen=4)
        out = []
        started = None
        last_voice = None
        t0 = time.monotonic()
        while not self.cancelled.is_set():
            try:
                frame = self.mic.read(1.0)
            except queue.Empty:
                continue
            now = time.monotonic()
            level = rms(frame)
            if started is None:
                pre.append(frame)
                self.noise.append(level)
                # Still waiting: if the room got quieter (music stopped), lower the bar to match.
                if len(pre) == pre.maxlen and now - t0 > max(0.5, grace * 0.8):
                    recent = sorted(list(self.noise)[-8:])
                    threshold = min(threshold, max(450.0, recent[len(recent) // 2] * 3.5))
                self._last_threshold = threshold
                if now - t0 < grace:
                    continue
                if level >= threshold:
                    started = last_voice = now
                    out.extend(pre)
                elif now - t0 > initial_timeout:
                    return b""
            else:
                out.append(frame)
                if level >= threshold * 0.8:
                    last_voice = now
                if now - started > max_s:
                    self._ran_long = True   # never paused: likely a TV or song, not someone talking to Ori
                    break
                if now - started > 0.3 and now - last_voice >= silence_s:
                    break
        return b"".join(out)

    VOCAB = ("Jarvis, Ori, Spotify, playlist, lyrics, alarm, timer, pomodoro, Notion, to-do list, calendar, "
             "today, tomorrow, YouTube, Netflix, Disney Plus, bass")

    def transcribe(self, pcm):
        if str(self.cfg.get("stt_provider", "openai")) == "openai":
            text = self._transcribe_openai(pcm)
            if text is not None:
                return text
        return self._transcribe_local(pcm)

    def _transcribe_openai(self, pcm):
        """OpenAI's transcription model: far more accurate than the small Whisper on the Pi,
        especially with accents and background noise. None = not available, use the Pi."""
        key = openai_key(self.cfg)
        if not key:
            return None
        import io
        import uuid
        buf = io.BytesIO()
        with wave.open(buf, "wb") as w:
            w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE); w.writeframes(pcm)
        boundary = uuid.uuid4().hex
        fields = {"model": self.cfg.get("openai_stt_model", "gpt-4o-mini-transcribe"), "language": "en",
                  "prompt": "Voice commands to a smart speaker called Jarvis. Words: " + self.VOCAB}
        body = b""
        for k, v in fields.items():
            body += f'--{boundary}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n{v}\r\n'.encode()
        body += (f'--{boundary}\r\nContent-Disposition: form-data; name="file"; filename="speech.wav"\r\n'
                 f"Content-Type: audio/wav\r\n\r\n").encode() + buf.getvalue() + f"\r\n--{boundary}--\r\n".encode()
        started = time.monotonic()
        try:
            req = urllib.request.Request("https://api.openai.com/v1/audio/transcriptions", data=body, headers={
                "Authorization": "Bearer " + key, "Content-Type": f"multipart/form-data; boundary={boundary}"})
            with urllib.request.urlopen(req, timeout=float(self.cfg.get("openai_timeout", 12))) as resp:
                text = (json.loads(resp.read()).get("text") or "").strip()
            log.info("transcribed in %.1f s (OpenAI)", time.monotonic() - started)
        except urllib.error.HTTPError as exc:
            log.warning("OpenAI transcription failed: HTTP %s %s", exc.code, exc.read()[:200].decode("utf-8", "replace"))
            return None
        except Exception as exc:
            log.warning("OpenAI transcription failed: %s", exc)
            return None
        if text.lower().strip(" .!") in ("", "you", "thank you", "thanks for watching", "bye"):
            return ""
        return text

    def _transcribe_local(self, pcm):
        audio = np.frombuffer(pcm, dtype=np.int16).astype(np.float32) / 32768.0
        segments, _ = self.whisper.transcribe(
            audio, language="en", beam_size=3, condition_on_previous_text=False,
            initial_prompt=self.VOCAB + ".")
        text = " ".join(s.text for s in segments).strip()
        # Whisper's favourite hallucinations on silence.
        if text.lower().strip(" .!") in ("", "you", "thank you", "thanks for watching", "bye"):
            return ""
        return text

    # ---------- understanding ----------
    def respond(self, text):
        hit = intents.match(text)
        if hit:
            name, args = hit
            if name == "noop":
                return "", False
            if name.startswith("memory."):
                m = self.memory
                say = {"memory.add": lambda: m.remember(args.get("text", "")),
                       "memory.forget": lambda: m.forget(args.get("text", "")),
                       "memory.list": m.what_i_know,
                       "memory.clear": m.forget_everything}[name]()
                return say, False
            if name == "wardrobe.style":
                return self.dress(args.get("vibe", "")), False
            if name == "wardrobe.check":
                return self.check_outfit(), False
            if name == "briefing":
                if args.get("greeting"):
                    self.ui.command("ui.night", mode="off")      # "good morning" also ends night mode
                return self.briefing(only_once=bool(args.get("greeting"))), False
            if name == "dj.start":
                return self.dj_start(args.get("mood", "")), False
            if name == "dj.stop":
                self.dj_active = False
                return self.ui.command("music.dj_stop").get("say", ""), False
            if name == "voice.next":
                return self.tts.next_voice(args.get("name")), False
            if name == "voice.keep":
                return "Lovely. I'll keep this voice.", False
            if name.startswith("eq."):
                say = self.eq.handle(name[3:], args.get("db"))
                from . import aec
                aec.keep_streams_on_canceller(eq=self.eq.on)
                return say, False
            if name == "music.pause" and self._alarm_ringing():
                return "", False   # "stop" silenced the alarm instead of the music
            reply = self.ui.command(name, **args)
            if "unknown command" in str(reply.get("error", "")):
                # The display app is older than the voice service (only one was restarted).
                log.warning("display app doesn't know %s yet; restart ori-ui", name)
                older = {"calendar.day": "calendar.today"}.get(name)
                if older:
                    reply = self.ui.command(older)
            say = reply.get("say") or ("" if reply.get("ok") else "Sorry, that didn't work.")
            if name == "ui.page" or name == "ui.theme":
                say = ""   # the screen already answers
            elif name in ("music.play", "music.pause", "music.next", "music.previous", "volume.up", "volume.down",
                          "lights.on", "lights.off", "volume.set"):
                say = ""   # an acknowledgement chime is enough
                self.tts.earcon("done")
            return say, False
        if not self.cfg.get("use_ai_fallback", True):
            return "Sorry, I can only do music, lights, alarms, timers, weather and your calendar.", False
        answer = self.ask_ai(text)
        action = self._parse_action(answer)
        if action is not None:
            return self._run_action(*action), False
        answer = self._spoken(answer)
        return answer, answer.rstrip().endswith("?")

    # ---------- AI-picked actions ----------
    @staticmethod
    def _parse_action(raw):
        """{"do": ...} -> (action, fields); anything else -> None (it's a spoken answer)."""
        m = re.search(r"\{.*\}", raw, re.S)
        if not m:
            return None
        try:
            data = json.loads(m.group(0))
        except ValueError:
            return None
        if not isinstance(data, dict):
            return None
        act = data.get("skill") or data.get("do") or data.get("intent")
        if not isinstance(act, str) or act.strip().lower() in ("chat", "say", "answer"):
            return None
        return act.strip().lower(), {k: v for k, v in data.items() if k not in ("skill", "do", "intent")}

    @staticmethod
    def _spoken(raw):
        """{"say": "..."} -> the sentence; plain text stays as it is."""
        m = re.search(r'"say"\s*:\s*"(.*?)"\s*}?\s*$', raw.strip(), re.S)
        text = m.group(1) if m else raw
        text = text.replace("*", "").replace("#", "").strip().strip("{}").strip()
        return text or "Hmm, I'm not sure."

    def _run_action(self, act, f):
        b = lambda v: v if isinstance(v, bool) else str(v).lower() in ("true", "on", "yes", "1")
        table_focus = lambda: ("focus." + (str(f.get("action")) if str(f.get("action")) in ("start", "stop", "break") else "start"), {})
        table = {
            "play": lambda: ("music.request", {"query": str(f.get("query", "")), "kind": str(f.get("kind", ""))}),
            "pause": lambda: ("music.pause", {}), "resume": lambda: ("music.play", {}),
            "next": lambda: ("music.next", {}), "previous": lambda: ("music.previous", {}),
            "what_song": lambda: ("music.what", {}), "shuffle": lambda: ("music.shuffle", {"on": b(f.get("on", True))}),
            "volume": lambda: ("volume.set", {"level": max(0, min(100, int(f["level"])))}) if "level" in f
                      else ("volume.down" if str(f.get("change")) == "down" else "volume.up", {}),
            "lights": lambda: ("lights.on" if b(f.get("on", True)) else "lights.off", {}),
            "device": lambda: ("device.named", {"name": str(f.get("name", "")), "on": b(f.get("on", True))}),
            "scene": lambda: ("scene.named", {"name": str(f.get("name", ""))}),
            "alarm": lambda: ("alarm.add", {"time": intents.parse_time(str(f.get("time", ""))) or "", "days": [],
                                            **({"music": str(f["music"])} if f.get("music") else {})}),
            "timer": lambda: ("timer.start", {"seconds": int(float(f.get("minutes", 0)) * 60)}),
            "stop_alarm": lambda: ("alarm.dismiss", {}),
            "open_app": lambda: ("app.open", {"name": str(f.get("name", "youtube"))}),
            "close_app": lambda: ("app.close", {}),
            "page": lambda: ("ui.page", {"page": str(f.get("page") or f.get("name") or "clock")}),
            "calendar": lambda: ("calendar.day", {"offset": 1 if str(f.get("day")) == "tomorrow" else 0}),
            "bus": lambda: ("bus.next", {"place": str(f.get("place", ""))}),
            "add_task": lambda: ("tasks.add", {"name": str(f.get("name", ""))}),
            "finish_task": lambda: ("tasks.complete", {"name": str(f.get("name", ""))}),
            "tasks": lambda: ("tasks.list", {}),
            "weather": lambda: ("weather.now", {}), "time": lambda: ("time.now", {}),
            "focus": lambda: table_focus(),
            "dark_mode": lambda: ("ui.theme", {"mode": "dark" if b(f.get("on", True)) else "light"}),
            "night_mode": lambda: ("ui.night", {"mode": "on" if b(f.get("on", True)) else "off"}),
        }
        def day_offset(word):
            import datetime as _dt
            w = str(word or "today").lower().strip()
            if "after" in w:
                return 2
            if w in ("tomorrow", "tmr"):
                return 1
            names = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
            for i, n in enumerate(names):
                if n.startswith(w[:3]) and len(w) >= 3:
                    return (i - _dt.date.today().weekday()) % 7
            return 0
        def due(word):
            import datetime as _dt
            if not word:
                return ""
            return (_dt.date.today() + _dt.timedelta(days=day_offset(word))).isoformat()
        control = {"pause": "music.pause", "resume": "music.play", "play": "music.play", "next": "music.next",
                   "skip": "music.next", "previous": "music.previous", "back": "music.previous"}
        table.update({
            "music_play": table["play"],
            "music_control": lambda: (("music.shuffle", {"on": f.get("action") == "shuffle_on"})
                                      if str(f.get("action", "")).startswith("shuffle")
                                      else (control[str(f.get("action", "")).lower()], {})),
            "volume": lambda: ("volume.mute", {}) if str(f.get("change")) == "mute"
                      else ("volume.set", {"level": max(0, min(100, int(f["level"])))}) if "level" in f
                      else ("volume.down" if str(f.get("change")) == "down" else "volume.up", {}),
            "calendar": lambda: ("calendar.day", {"offset": day_offset(f.get("day"))}),
            "tasks_read": table["tasks"],
            "task_add": lambda: ("tasks.add", {"name": str(f.get("name", "")), "due": due(f.get("day"))}),
            "task_done": table["finish_task"],
            "alarm_set": table["alarm"], "alarm_next": lambda: ("alarm.next", {}), "alarm_stop": table["stop_alarm"],
            "date": lambda: ("date.today", {}),
            "watch": lambda: ("app.open", {"name": str(f.get("app") or f.get("name") or "youtube")}),
            "show_page": lambda: ("ui.page", {"page": str(f.get("page") or f.get("name") or "clock")}),
            "focus": lambda: ("focus.garden", {}) if str(f.get("action")) == "garden" else table_focus(),
            "screen": lambda: ("ui.style", {"mode": str(f.get("mode"))}) if str(f.get("mode")) in ("glass", "bubble")
                      else ("ui.night", {"mode": "on"}) if str(f.get("mode")) == "night"
                      else ("ui.night", {"mode": "off"}) if str(f.get("mode")) == "day"
                      else ("ui.theme", {"mode": "dark" if str(f.get("mode")) == "dark" else "light"}),
        })
        if act == "briefing":
            return self.briefing()
        if act == "wardrobe":
            return self.dress(str(f.get("vibe") or ""))
        if act == "wardrobe_check":
            return self.check_outfit()
        if act == "bus_watch":
            return self.ui.command("bus.watch", place=str(f.get("place") or "")).get("say", "Okay.")
        if act == "dj":
            return self.dj_start(str(f.get("mood") or ""))
        if act == "bass":
            change = str(f.get("change", "more")).lower()
            return self.eq.handle(change if change in ("more", "less", "on", "off") else "more")
        try:
            name, args = table[act]()
        except (KeyError, ValueError, TypeError):
            log.info("AI picked an action Ori doesn't have: %s %s", act, f)
            return "Sorry, I can't do that yet."
        if name == "alarm.add" and not args["time"]:
            return "What time should the alarm be?"
        if name == "timer.start" and args["seconds"] <= 0:
            return "How long should the timer be?"
        log.info("AI chose %s %s", name, args)
        reply = self.ui.command(name, **args)
        return reply.get("say") or ("Okay." if reply.get("ok") else "Sorry, that didn't work.")

    def _alarm_ringing(self):
        # "stop" while an alarm rings should stop the alarm, not the music.
        res = self.ui.command("alarm.dismiss")
        return res.get("say") == "Okay."

    # ---------- wardrobe: "what should I wear", "dress me for a date" ----------
    def dress(self, vibe=""):
        from ..services.wardrobe import parse_looks, stylist_messages
        vibe = (vibe or "").strip() or "something good for today"
        closet = self.ui.command("wardrobe.closet")
        items = closet.get("items") or []
        if len(items) < 3:
            return "Your wardrobe needs a few more pieces first. Add them from your phone."
        self.ui.command("ui.page", page="wardrobe")
        looks = parse_looks(self._complete_slow(stylist_messages(items, vibe, closet.get("weather", ""))))
        res = self.ui.command("wardrobe.looks", looks=looks)
        if not res.get("ok") or not res.get("applied"):
            return self.ui.command("wardrobe.shuffle").get("say") or "Here's an idea."
        more = " Say next look for another idea." if len(looks) > 1 else ""
        return (looks[0].get("reason") or res.get("say") or "Here's an idea.") + more

    def check_outfit(self):
        """'Does this match?': the AI looks at the outfit on the board (with its photos)."""
        p = self.ui.command("wardrobe.check_payload")
        if not p.get("messages"):
            return "Put at least two pieces on the board first."
        self.ui.command("ui.page", page="wardrobe")
        text = self._ask_openai(p["messages"], timeout=30) if p.get("vision") else self._complete_slow(p["messages"])
        return self.ui.command("wardrobe.check_result", text=text or "").get("say") or "I couldn't check it just now."

    # ---------- speaking up by itself ----------
    def _announce(self, text, wait=30):
        """Say something Ori decided to say (not an answer): waits for a conversation to finish."""
        until = time.monotonic() + wait
        while (self.busy or self.dj_talking) and time.monotonic() < until:
            time.sleep(0.5)
        if not text or self.busy:
            return
        log.info("saying: %s", text)
        self.dj_talking = True       # so Ori's own voice can't wake it
        try:
            self.state("speaking", heard="", reply=text)
            with self._ducked():
                self.tts.say(self._address(text))
        finally:
            self.dj_talking = False
            self.state("idle")

    def _auto_briefing(self):
        time.sleep(float(self.cfg.get("briefing_delay", 4)))   # let "Okay" / the alarm stop first
        text = self.briefing(only_once=True)
        if text:
            self._announce(text, wait=60)

    BRIEF_PROMPT = (
        "You are a warm, witty British butler giving the user their morning briefing out loud. Using ONLY the facts "
        "given, write 3 to 5 short spoken sentences: a greeting that fits the day, the weather (and whether to take an "
        "umbrella), today's plans in time order, what's due today, and the bus if one is given. Mention anything coming "
        "up soon from what you know about the user, such as an exam this week. Skip anything missing or empty. "
        "No lists, no emoji, no markdown, never say your own name."
    )

    def briefing(self, only_once=False):
        """'Good morning' (once a day), 'brief me', or after a wake-up alarm: your day in a few sentences."""
        import datetime as _dt
        today = _dt.date.today().isoformat()
        if only_once and getattr(self, "_briefed_on", "") == today:
            return "Good morning." if time.localtime().tm_hour < 12 else "Hello again."
        self._briefed_on = today
        facts = []
        for label, cmd, args in (("Calendar", "calendar.day", {"offset": 0}), ("Weather", "weather.now", {}),
                                 ("To-do", "tasks.list", {"which": "today"}), ("Bus", "bus.next", {}),
                                 ("Next alarm", "alarm.next", {})):
            try:
                r = self.ui.command(cmd, **args)
            except Exception:
                continue
            say = (r.get("say") or "").strip()
            if r.get("ok") and say and not re.search(r"isn't set up|not set up|no bus stops|sign in", say, re.I):
                facts.append(f"{label}: {say}")
        when = time.strftime("%A %-d %B, %-I:%M %p")
        messages = [{"role": "system", "content": self.BRIEF_PROMPT + "\n\n" + self.memory.context(small=True)},
                    {"role": "user", "content": f"It is {when}.\n" + "\n".join(facts)}]
        text = None
        try:
            text = self._complete(messages)
        except Exception as exc:
            log.info("briefing AI failed: %s", exc)
        text = self._spoken(text) if text else ""
        if not text or text.startswith("Hmm") or "{" in text:
            hour = time.localtime().tm_hour
            hello = "Good morning." if hour < 12 else "Good afternoon." if hour < 18 else "Good evening."
            text = " ".join([hello] + [f.split(": ", 1)[1] for f in facts])
        log.info("briefing: %s", text)
        return text

    # ---------- DJ: Jarvis talks between songs ----------
    DJ_PROMPT = (
        "You are a witty, warm British butler who is also the DJ on the user's smart clock, speaking out loud between songs. "
        "Write ONE short line (at most 22 words) that leads into the next song, naming its title and artist naturally. "
        "Vary it: sometimes a fun fact you're sure of, a nod to the time of day or the weather, the mood, or something you know "
        "about the user (gently, only if it fits). Never say your own name, never use emoji, no quotation marks."
    )

    @contextlib.contextmanager
    def _ducked(self, percent=None):
        """Music goes quieter (not off) while Ori speaks over it."""
        from . import aec
        duck = self.own_audio and self.cfg.get("duck_music", True)
        if duck:
            aec.duck_players(percent if percent is not None else int(self.cfg.get("duck_to", 30)))
        try:
            yield
        finally:
            if duck:
                aec.duck_players(100)

    def _dj_line(self, track, opening=False, prev=None, mood=""):
        hour = time.localtime().tm_hour
        when = "morning" if hour < 12 else "afternoon" if hour < 18 else "evening" if hour < 23 else "late night"
        ask = (f"It's {time.strftime('%A')} {when}, {time.strftime('%-I:%M %p')}. "
               + (f"The set's mood: {mood}. " if mood else "")
               + ("This is the very start of your DJ set: greet the user briefly and introduce the first song. " if opening
                  else f"The song that just ended: {prev['title']} by {prev['artist']}. " if prev else "")
               + f"Next song: {track['title']} by {track['artist']}.")
        messages = [{"role": "system", "content": self.DJ_PROMPT + "\n\n" + self.memory.context(small=True)},
                    {"role": "user", "content": ask}]
        line = None
        try:
            line = self._complete(messages)
        except Exception as exc:
            log.info("DJ line failed: %s", exc)
        line = self._spoken(line) if line else ""
        if not line or line.startswith("Hmm") or "{" in line:
            line = (f"Good {when}. Let's begin with {track['title']} by {track['artist']}." if opening
                    else f"Up next, {track['title']} by {track['artist']}.")
        return line.strip('"')

    def dj_start(self, mood=""):
        res = self.ui.command("music.dj_start", mood=mood)
        if not res.get("ok") or not res.get("first"):
            return res.get("say") or "Sorry, I couldn't start the DJ."
        self._dj_first = res["first"]["id"]
        self.dj_active = True
        self.dj_mood = mood
        return self._dj_line(res["first"], opening=True, mood=mood)

    def _dj_touch(self, mood):
        line = self.dj_start(mood)
        if line:
            self._announce(line)

    def _dj_talk(self, line):
        if self.busy:
            return
        log.info("DJ: %s", line)
        self.dj_talking = True
        try:
            self.state("speaking", heard="", reply=line)
            with self._ducked(int(self.cfg.get("dj_duck_to", 35))):
                self.tts.say(line)
        finally:
            self.dj_talking = False
            self.state("idle")

    def _dj_loop(self):
        """While DJ mode is on: write the next song's intro near the end of a song, then say it
        over the start of the next one (music turned down), every few songs."""
        every = max(1, int(self.cfg.get("dj_talk_every", 2)))
        said_for, lines, quiet_checks = None, {}, 0
        while True:
            time.sleep(2 if self.dj_active else 15)
            try:
                st = self.ui.command("music.dj_state")
            except Exception:
                continue
            if not st.get("on"):
                if self.dj_active:
                    log.info("DJ mode ended")
                self.dj_active, said_for, lines = False, None, {}
                continue
            self.dj_active = True
            cur, nxt, idx = st.get("current") or {}, st.get("next"), int(st.get("index", -1))
            if said_for is None:
                said_for = getattr(self, "_dj_first", None) or cur.get("id")
            # Get the next intro ready ~30 s before this song ends, so Jarvis speaks right on cue.
            if nxt and (idx + 1) % every == 0 and nxt["id"] not in lines and st.get("remaining_ms", 1e9) < 30000:
                lines[nxt["id"]] = self._dj_line(nxt, prev=cur, mood=getattr(self, "dj_mood", ""))
            if cur.get("id") and cur["id"] != said_for:
                said_for = cur["id"]
                line = lines.pop(cur["id"], None)
                if line and st.get("playing") and st.get("progress_ms", 0) < 20000:
                    self._dj_talk(line)

    def ask_ai(self, text):
        self.memory.new_session_if_idle(self._complete)   # a long gap: file the last chat in the diary
        local_only = str(self.cfg.get("ai_provider", "openai")) != "openai"
        system = ((ROUTER_PROMPT if self.cfg.get("ai_actions", True) else SYSTEM_PROMPT)
                  + (f'\nWhen chatting, sometimes call the user "{self.cfg["call_me"]}".' if self.cfg.get("call_me") else "")
                  + "\n\n" + self.memory.context(small=local_only))
        messages = [{"role": "system", "content": system}, *self.memory.conversation(),
                    {"role": "user", "content": text}]
        thinking = None
        if self.cfg.get("thinking_sound", True):
            # Only say "One moment" if the answer is actually slow.
            thinking = threading.Timer(float(self.cfg.get("thinking_after", 1.2)), self.tts.say, args=(self.tts.thinking,))
            thinking.daemon = True
            thinking.start()
        started = time.monotonic()
        answer, used = self._complete(messages, with_name=True)
        if thinking is not None:
            thinking.cancel()
        if answer is None:
            return '{"say": "Sorry, my thinking brain isn\'t answering right now."}'
        log.info("AI answered in %.1f s (%s)", time.monotonic() - started,
                 self.cfg.get("openai_model") if used == "openai" else self.cfg["ollama_model"])
        return answer

    def _complete_slow(self, messages):
        """Like _complete, with more time (the stylist sends the whole closet)."""
        if str(self.cfg.get("ai_provider", "openai")) == "openai":
            answer = self._ask_openai(messages, timeout=30)
            if answer is not None:
                return answer
        return self._ask_local(messages)

    def _complete(self, messages, with_name=False):
        """ChatGPT first (if set up), then the AI on the Pi. Returns the text (or None)."""
        order = ["openai", "local"] if str(self.cfg.get("ai_provider", "openai")) == "openai" else ["local"]
        for provider in order:
            answer = self._ask_openai(messages) if provider == "openai" else self._ask_local(messages)
            if answer is not None:
                return (answer, provider) if with_name else answer
        return (None, "") if with_name else None

    # ---------- ChatGPT (OpenAI API) ----------
    def _openai_key(self):
        return openai_key(self.cfg)

    def _ask_openai(self, messages, timeout=None):
        key = self._openai_key()
        if not key:
            if not getattr(self, "_warned_key", False):
                log.warning("no OpenAI key found (OPENAI_API_KEY in ~/AIClock/.env or ~/.config/ori/keys/openai.env); "
                            "using the AI on the Pi")
                self._warned_key = True
            return None
        body = {"model": self.cfg.get("openai_model", "gpt-5.4-mini"), "messages": messages,
                "max_completion_tokens": 300, "reasoning_effort": "none"}
        for _ in range(3):
            try:
                req = urllib.request.Request("https://api.openai.com/v1/chat/completions", data=json.dumps(body).encode(),
                                             headers={"Content-Type": "application/json", "Authorization": "Bearer " + key})
                with urllib.request.urlopen(req, timeout=float(timeout or self.cfg.get("openai_timeout", 12))) as resp:
                    return json.loads(resp.read())["choices"][0]["message"]["content"].strip()
            except urllib.error.HTTPError as exc:
                detail = exc.read()[:300].decode("utf-8", "replace")
                # Older or different models: drop the settings they don't take, and try again.
                if exc.code == 400 and "reasoning" in detail and "reasoning_effort" in body:
                    body.pop("reasoning_effort")
                    continue
                if exc.code == 400 and "max_completion_tokens" in detail:
                    body["max_tokens"] = body.pop("max_completion_tokens")
                    continue
                log.warning("ChatGPT failed: HTTP %s %s", exc.code, detail[:200])
                return None
            except Exception as exc:
                log.warning("ChatGPT failed: %s", exc)
                return None
        return None

    # ---------- the AI on the Pi (Hailo-10H, hailo-ollama) ----------
    def _ask_local(self, messages):
        # Same shape as the old assistant used: the Hailo-10H server rejects extra fields
        # like keep_alive with a 500 error.
        payload = {"model": self.cfg["ollama_model"], "messages": messages, "stream": False,
                   "options": {"temperature": 0.4, "num_predict": int(self.cfg.get("ai_max_words", 45) * 1.4)}}
        plain = {k: v for k, v in payload.items() if k != "options"}
        single = dict(plain, messages=[messages[0], messages[-1]])
        shapes = (payload, plain, single)
        for i in range(self._ai_shape, len(shapes)):
            try:
                req = urllib.request.Request(self.cfg["ollama_url"], data=json.dumps(shapes[i]).encode(),
                                             headers={"Content-Type": "application/json"})
                with urllib.request.urlopen(req, timeout=float(self.cfg.get("ai_timeout", 120))) as resp:
                    answer = json.loads(resp.read())["message"]["content"].strip()
                self._ai_shape = i
                return answer
            except urllib.error.HTTPError as exc:
                log.warning("local AI failed: HTTP %s %s", exc.code, exc.read()[:200].decode("utf-8", "replace"))
            except Exception as exc:
                log.warning("local AI failed: %s", exc)
                return None
        return None


# Voice styles. "butler": a calm, crisp British male voice with a little polish
# (Piper's en_GB "alan", lowered slightly, warmer bass, a touch of room reverb).
# "ori": the original bright, high voice.
VOICES = {
    "butler": {"model": "en_GB-alan-medium", "url": "en/en_GB/alan/medium",
               "fx": ["treble", "+2", "reverb", "8", "60", "20", "0", "0", "-14", "norm", "-1"],
               "thinking": "One moment."},
    "ori": {"model": None, "fx": None, "thinking": "Hmm, let me think."},
}
DEFAULT_VOICE_STYLE = ("Voice: a calm, friendly British assistant, light and smooth, not deep. "
                       "Crisp, clear diction, a gentle smile in the voice, brisk natural pace. Never gravelly.")
VOICE_HOST = "https://huggingface.co/rhasspy/piper-voices/resolve/main/"


class Speaker:
    """Piper kept in memory; sox for the voice style's effects; paplay to the speakers."""

    def __init__(self, cfg):
        self.cfg = cfg
        self.voice = None
        self.proc = None
        self.lock = threading.Lock()
        self.style = VOICES.get(str(cfg.get("voice_style", "butler")).lower(), VOICES["ori"])
        model = self._model_path()
        self.model = model
        try:
            from piper.voice import PiperVoice
            self.voice = PiperVoice.load(str(model))
        except Exception as exc:
            log.warning("Piper in-process failed (%s); will use the piper command per reply", exc)
        self.sox = shutil.which("sox")
        self.assets = HERE / "assets"

    def _synth(self, text, path):
        if self.voice is not None:
            with wave.open(str(path), "wb") as wav:
                if hasattr(self.voice, "synthesize_wav"):      # piper-tts >= 1.3
                    self.voice.synthesize_wav(text, wav)
                else:                                          # piper-tts 1.2
                    self.voice.synthesize(text, wav)
            return
        subprocess.run([sys.executable, "-m", "piper", "--model", str(self.model), "--output_file", str(path)],
                       input=text, text=True, check=True, capture_output=True, timeout=30)

    def say(self, text):
        if str(self.cfg.get("tts_provider", "openai")) == "openai" and not self._openai_down():
            with self.lock:
                if self._say_openai(text):
                    return
        self._say_piper(text)

    VOICE_LIST = ["ballad", "verse", "ash", "cedar", "marin", "sage", "coral", "alloy", "echo", "shimmer"]

    @property
    def voice_name(self):
        from ..core.config import STATE_DIR
        try:
            saved = (STATE_DIR / "openai_voice").read_text().strip()
            if saved:
                return saved
        except OSError:
            pass
        return self.cfg.get("openai_voice", "ballad")

    def next_voice(self, name=None):
        """'Try a different voice': step through OpenAI's voices; Ori remembers the last one."""
        from ..core.config import STATE_DIR
        if name not in self.VOICE_LIST:
            cur = self.voice_name
            name = self.VOICE_LIST[(self.VOICE_LIST.index(cur) + 1) % len(self.VOICE_LIST)] if cur in self.VOICE_LIST \
                else self.VOICE_LIST[0]
        STATE_DIR.mkdir(parents=True, exist_ok=True)
        (STATE_DIR / "openai_voice").write_text(name)
        return f"How about this voice? I'm {name.capitalize()}. Say keep this voice, or try a different voice."

    def _openai_down(self):
        # After a failure, stay on the Pi voice for 10 minutes instead of trying (and waiting) every time.
        return time.monotonic() < getattr(self, "_openai_retry_at", 0)

    def _say_openai(self, text):
        """OpenAI's voice, streamed as raw audio into paplay so it starts speaking straight away."""
        key = openai_key(self.cfg)
        if not key:
            return False
        body = {"model": self.cfg.get("openai_tts_model", "gpt-4o-mini-tts"), "input": text[:4000],
                "voice": self.voice_name, "response_format": "pcm",
                "instructions": (DEFAULT_VOICE_STYLE + " " + str(self.cfg.get("openai_voice_style") or "")).strip()}
        try:
            req = urllib.request.Request("https://api.openai.com/v1/audio/speech", data=json.dumps(body).encode(),
                                         headers={"Authorization": "Bearer " + key, "Content-Type": "application/json"})
            resp = urllib.request.urlopen(req, timeout=float(self.cfg.get("openai_timeout", 12)))
        except urllib.error.HTTPError as exc:
            log.warning("OpenAI voice failed: HTTP %s %s; using the Pi voice", exc.code,
                        exc.read()[:200].decode("utf-8", "replace"))
            self._openai_retry_at = time.monotonic() + 600
            return False
        except Exception as exc:
            log.warning("OpenAI voice failed: %s; using the Pi voice", exc)
            self._openai_retry_at = time.monotonic() + 600
            return False
        # 24 kHz, 16-bit, mono PCM
        self.proc = subprocess.Popen(["paplay", "--raw", "--format=s16le", "--rate=24000", "--channels=1"],
                                     stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            with resp:
                while True:
                    chunk = resp.read(4800)
                    if not chunk or self.proc is None or self.proc.poll() is not None:
                        break
                    self.proc.stdin.write(chunk)
            if self.proc is not None and self.proc.stdin:
                self.proc.stdin.close()
                self.proc.wait()
        except (BrokenPipeError, OSError):
            pass   # stopped (knob or "cancel") while speaking
        finally:
            self.proc = None
        return True

    def _say_piper(self, text):
        with self.lock, tempfile.TemporaryDirectory() as tmp:
            raw, out = Path(tmp) / "raw.wav", Path(tmp) / "out.wav"
            try:
                self._synth(text, raw)
                fx = self._effects()
                if self.sox and fx:
                    subprocess.run([self.sox, str(raw), str(out), *fx], check=True, timeout=20)
                else:
                    out = raw
                self._play(out)
            except Exception as exc:
                log.warning("speech failed: %s", exc)

    @property
    def thinking(self):
        return self.style["thinking"]

    def _effects(self):
        if self.cfg.get("sox_effects"):
            return str(self.cfg["sox_effects"]).split()
        if self.style["fx"] is not None:
            return self.style["fx"]
        return ["pitch", str(self.cfg["pitch"])] if self.cfg.get("pitch") else []

    def _model_path(self):
        """The style's Piper voice, downloaded once into ~/.local/share/ori/models/voices."""
        name = self.style.get("model")
        if not name:
            return Path(self.cfg["piper_model"])
        from ..core.config import MODELS_DIR
        folder = MODELS_DIR / "voices"
        onnx = folder / f"{name}.onnx"
        if onnx.exists() and (folder / f"{name}.onnx.json").exists():
            return onnx
        try:
            folder.mkdir(parents=True, exist_ok=True)
            log.info("downloading the %s voice (about 60 MB, first time only)…", name)
            for suffix in (".onnx.json", ".onnx"):
                tmp = folder / f"{name}{suffix}.part"
                with urllib.request.urlopen(VOICE_HOST + self.style["url"] + f"/{name}{suffix}", timeout=60) as r, \
                        open(tmp, "wb") as f:
                    shutil.copyfileobj(r, f)
                tmp.rename(folder / f"{name}{suffix}")
            return onnx
        except Exception as exc:
            log.warning("couldn't download the %s voice (%s); using Ori's usual voice", name, exc)
            self.style = VOICES["ori"]
            return Path(self.cfg["piper_model"])

    def earcon(self, name):
        path = self.assets / f"{name}.wav"
        if path.exists():
            subprocess.Popen(["paplay", str(path)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def _play(self, path):
        self.proc = subprocess.Popen(["paplay", str(path)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.proc.wait()
        self.proc = None

    def stop(self):
        p = self.proc
        if p and p.poll() is None:
            p.terminate()


def main():
    cfg = config.load()
    logsetup.setup("ori-voice", cfg["logging"]["debug"])
    if not cfg["voice"].get("enabled", True):
        log.info("voice disabled in config; exiting")
        return 0
    from . import aec
    aec.setup(cfg["voice"], cfg["audio"].get("start_volume", 0))
    Voice(cfg["voice"]).run()


if __name__ == "__main__":
    sys.exit(main())
