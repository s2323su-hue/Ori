"""Settings: defaults, overridden by ~/.config/ori/ori.toml.

Secrets are never stored here. Ori reads them from the files your old
AIClock install already uses (paths below), so nothing has to be copied.
"""
import copy
import os
import tomllib
from pathlib import Path

HOME = Path.home()
LEGACY = HOME / "AIClock"

CONFIG_DIR = Path(os.environ.get("XDG_CONFIG_HOME", HOME / ".config")) / "ori"
DATA_DIR = Path(os.environ.get("XDG_DATA_HOME", HOME / ".local/share")) / "ori"
STATE_DIR = Path(os.environ.get("XDG_STATE_HOME", HOME / ".local/state")) / "ori"
CACHE_DIR = Path(os.environ.get("XDG_CACHE_HOME", HOME / ".cache")) / "ori"
RUNTIME_DIR = Path(os.environ.get("XDG_RUNTIME_DIR", f"/tmp/ori-{os.getuid()}"))
SOCKET_PATH = RUNTIME_DIR / "ori.sock"

# Where keys and voice models live once the old app is retired
# (tools/retire_old_app.sh moves them here). Until then, the old folder is used.
KEYS_DIR = CONFIG_DIR / "keys"
MODELS_DIR = DATA_DIR / "models"


def _pick(new, old):
    return str(new) if Path(new).exists() else str(old)

DEFAULTS = {
    "location": {"name": "Singapore", "lat": 1.3521, "lon": 103.8198, "timezone": "Asia/Singapore"},
    "display": {
        "theme": "auto",          # "auto" | "light" | "dark"
        "show_cursor": False,
        "style": "bubble",        # bubble (the original) | glass (Liquid Glass)
        "wallpaper": "auto",      # auto (your photos, else soft) | photo | soft | forest | album | off
        "photo_minutes": 10,      # on shuffle, a new photo this often (photos: ~/.local/share/ori/wallpapers/)     # true to see the mouse pointer (e.g. with a mouse plugged in)
        "dark_from": "19:00",     # used when theme = auto
        "dark_until": "07:00",
        "palette": "blue",        # blue | coral | mint | lilac
        "clock_font": "Fredoka",  # "Fredoka" (bubbly) or "Nunito" (rounded, narrower)
        "clock_size": 480,        # digit height in px
        "clock_weight": 8,        # extra digit thickness in px (0 = the plain font)
        "clock_24h": True,        # the starting choice; the clock face editor remembers yours
        "start_page": "clock",
    },
    "night": {
        "enabled": True,
        "from": "23:00",          # night mode starts
        "until": "07:00",         # and ends
        "dim": 0.6,               # how much darker (0 = none, 0.85 = very dark)
        "red": True,              # StandBy-style red clock at night (easier on the eyes)
        "wake_seconds": 20,       # a tap brightens the screen for this long
    },
    "spotify": {
        "env_file": _pick(KEYS_DIR / "spotify.env", LEGACY / ".env"),
        "cache_file": _pick(KEYS_DIR / "spotify_cache", LEGACY / ".spotify_cache"),
        "local_device": "AI Clock",
        "only_local": True,       # always play on the clock itself (waking Soloist if needed), never on your phone
        "soloist_bin": "/usr/local/bin/soloist",
        "soloist_ws": "127.0.0.1:8765",
        "poll_seconds": 4.0,
    },
    "calendar": {
        "enabled": True,
        "token_file": _pick(KEYS_DIR / "google_token.json", LEGACY / "token.json"),
        "credentials_file": _pick(KEYS_DIR / "google_credentials.json", LEGACY / "credentials.json"),
        "days": 3,
        # Every calendar ticked in Google Calendar's sidebar is shown. To pick by hand,
        # list names here (e.g. ["Personal", "School"]); "hide" removes some by name.
        "calendars": [],
        "hide": [],
    },
    # Share the Focus timer and today's garden on your Wi-Fi (for the Art Matrix "Ori Garden").
    "share": {"enabled": True, "port": 8790},
    "tasks": {
        "enabled": True,
        # The old app's Notion settings (token + database id); moved to keys/ when it's retired.
        "notion_file": _pick(KEYS_DIR / "notion.json", LEGACY / "config" / "ori_notion.json"),
        "poll_seconds": 60,
    },
    # Singapore buses (LTA DataMall). Add places as [[buses.places]] name/stop/walk/icon.
    # Wardrobe: "auto" uses the AI cutout on the Pi when it's set up (ori/tools/setup_cutout.sh),
    # "colour" always uses the phone's own colour-based cutout.
    "wardrobe": {"cutout": "auto", "cutout_model": "isnet-general-use"},
    "buses": {"enabled": True, "env_file": KEYS_DIR / "lta.env", "key": "", "places": [],
              "nudge_lead": 1,       # leave-now nudge when you must leave within this many minutes
              "nudge_voice": True},  # false = only the banner on screen
    # Which smart-home system the Rooms page and "lights off" use: "homeassistant" or "tuya".
    # "auto": Home Assistant once its token is set up, otherwise Tuya.
    "rooms": {"provider": "auto"},
    "homeassistant": {
        "enabled": True,
        "env_file": KEYS_DIR / "homeassistant.env",   # HA_URL=..., HA_TOKEN=...
        "url": "",                # or set here instead of the env file
        "entities": [],           # only these (e.g. ["light.desk_strip"]); empty = all lights, switches, fans, air-con
        "exclude": [],            # hide these entity ids (and scenes/scripts)
        "poll_seconds": 4,
    },
    "tuya": {
        "enabled": True,
        "env_file": _pick(KEYS_DIR / "tuya.env", LEGACY / "tuya" / ".env"),
        "devices_file": _pick(KEYS_DIR / "tuya_devices.json", LEGACY / "tuya" / "devices.json"),
        "space_id": "65339963",
        "refresh_seconds": 120,
    },
    "apps": {
        "zoom": 1.0,              # Chromium page zoom for the Watch apps
        "user_agent": "",         # set if a service says the browser isn't supported
        "extra_flags": [],        # extra Chromium flags, e.g. ["--disable-gpu"]
        "youtube_touchpad": False,
        "swipe_px": 70,           # finger travel per move when swiping in YouTube (smaller = faster)
        "max_width": 1280,        # video quality cap, so the Pi can keep up
        "max_height": 720,        #   (raise to 1920 x 1080 to try full HD)
        "max_fps": 30,  # swipe/tap remote on YouTube instead of tapping tiles directly
        # Apps opened in full-screen Chromium instead of inside Ori. Netflix and Disney+
        # need "protected content" (Widevine), which only real Chromium has here.
        "chromium": ["netflix", "disney"],
        "chromium_fullscreen": True,    # knob 2 drops out of full-screen so the keyboard can show
    },
    "encoders": {"port": "/dev/ttyUSB0", "baud": 9600, "volume_step": 3,
                 "clicks_per_step": 2},   # knobs 1 and 2: clicks needed per move (1 = most sensitive)
    "audio": {"alarm_sound": "", "volume_max": 100,
              "start_volume": 80,    # the first start only; after that Ori uses your last volume (0 = leave it); volume_max up to 150 boosts past 100%
              # Wake-up music: starts at wake_start_volume and fades up over wake_fade_seconds;
              # the chime plays instead if music hasn't started after wake_music_timeout seconds.
              "wake_start_volume": 12, "wake_fade_seconds": 90, "wake_music_timeout": 25,
              "alarm_briefing": True},   # Jarvis gives the day's briefing after a morning alarm
    "lyrics": {"line_seconds": 3.2, "chaos": 1.0, "style": "stage", "backdrop_motion": False},
    "voice": {
        "enabled": True,
        "wake_model": _pick(MODELS_DIR / "hey_ori.onnx", LEGACY / "hey_ori.onnx"),
        # "hey_jarvis" (openWakeWord's ready-made model, very reliable) or "hey_ori" (your own model).
        # Also available: "alexa", "hey_mycroft".
        "wake_word": "hey_jarvis",
        "wake_threshold": 0.5,
        "wake_frames": 2,            # frames in a row "Hey Ori" must score (more = fewer false wake-ups)
        "wake_vad": 0.5,             # only a human voice can wake Ori (0 = off)
        "busy_room_boost": 0.2,      # how much clearer "Hey Ori" must be while a TV or music is on
        "ignore_background": True,   # after a false wake-up, stay quiet instead of answering the TV
        "mic_source": "ori_aec_mic",
        # Memory (~/.local/share/ori/memory.json): the conversation so far, lasting facts
        # about you, and a diary of past chats. learn = let the AI pick facts out by itself.
        # DJ mode: Jarvis talks between songs every N songs, with the music turned down to dj_duck_to %.
        "dj_talk_every": 2, "dj_duck_to": 35,
        # Turn the music down (to duck_to %) while Ori answers you, instead of talking over it.
        "duck_music": True, "duck_to": 30,
        "memory": {"learn": True, "session_gap": 30, "conversation_turns": 10, "max_facts": 80, "max_diary": 60},
        "echo_cancel": True,
        "eq": True,                  # bass-heavy equaliser for music (not Ori's voice)
        "eq_bass": 8,                # dB of bass boost to start with; "more/less bass" changes it
        "eq_treble": 1.5,            # a little sparkle on top         # Ori sets up echo cancellation itself so it can hear you over music
        "wake_threshold_music": 0.35, # wake word sensitivity while Ori itself is playing music
        "whisper_model": "base.en",
        "piper_model": _pick(MODELS_DIR / "voices" / "en_US-lessac-medium.onnx", LEGACY / "voices" / "en_US-lessac-medium.onnx"),
        "pitch": 320,                # only for voice_style = "ori"
        # "butler": calm British male voice (downloaded the first time); "ori": the original high voice.
        "voice_style": "butler",     # the Pi's own voice (used offline / as backup)
        # OpenAI voice and speech-to-text (same key as ChatGPT); the Pi's own takes over if unavailable.
        "tts_provider": "openai",    # "openai" or "piper"
        "openai_voice": "ballad",    # alloy, ash, ballad, coral, echo, sage, shimmer, verse, marin, cedar
        "openai_voice_style": "",    # extra instructions, e.g. "warm and cheerful, a bit faster"
        "stt_provider": "openai",    # "openai" or "local" (Whisper on the Pi)
        "openai_stt_model": "gpt-4o-mini-transcribe",
        "listen_wait": 8.0,          # seconds Ori waits for you to start talking after the chime
        "end_pause": 1.6,            # how long you can pause mid-sentence before Ori stops listening
        "listen_max": 15.0,          # longest request
        "call_me": "",               # e.g. "sir": how Ori addresses you in its answers
        # "openai": ChatGPT (fast; key OPENAI_API_KEY from the old app's .env or keys/openai.env),
        # falling back to the AI on the Pi when offline. "local": only the AI on the Pi.
        "ai_provider": "openai",
        "openai_model": "gpt-5.4-mini",
        "thinking_after": 1.2,       # say "One moment" only if the answer takes longer than this
        "ollama_url": "http://localhost:8000/api/chat",
        # qwen2.5 1.5B answers about twice as fast as llama3.2 3B on the Hailo-10H.
        "ollama_model": "qwen2.5-instruct:1.5b",
        "ai_max_words": 45,          # longer answers take longer to write and to say
        "thinking_sound": True,
        "ai_actions": True,          # the AI can also run Ori's commands for anything the quick rules miss      # say "Hmm, let me think" while the AI works
        "use_ai_fallback": True,
    },
    "logging": {"debug": False},
}


def _merge(base, extra):
    for key, value in extra.items():
        if isinstance(value, dict) and isinstance(base.get(key), dict):
            _merge(base[key], value)
        else:
            base[key] = value
    return base


LOAD_ERROR = ""   # set when ori.toml has a mistake; Ori then starts with the defaults


def load():
    global LOAD_ERROR
    cfg = copy.deepcopy(DEFAULTS)
    path = CONFIG_DIR / "ori.toml"
    if path.exists():
        try:
            with path.open("rb") as handle:
                _merge(cfg, tomllib.load(handle))
            LOAD_ERROR = ""
        except tomllib.TOMLDecodeError as exc:
            # A typo shouldn't take the whole clock down: warn and carry on with the defaults.
            LOAD_ERROR = f"ori.toml has a mistake ({exc}); using the default settings"
            import sys
            print("WARNING: " + LOAD_ERROR, file=sys.stderr)
    for folder in (CONFIG_DIR, DATA_DIR, STATE_DIR, CACHE_DIR, RUNTIME_DIR):
        folder.mkdir(parents=True, exist_ok=True)
    return cfg


def read_env_file(path):
    """Tiny KEY=VALUE reader so we don't depend on python-dotenv."""
    values = {}
    path = Path(path)
    if not path.exists():
        return values
    for line in path.read_text().splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        key = key.strip().removeprefix("export ").strip()
        value = value.strip().strip('"').strip("'")
        values[key] = value
    return values
