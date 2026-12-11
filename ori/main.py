"""Ori display app. Run:  python3 -m ori.main"""
import datetime as dt
import os
import signal
import subprocess
import sys
import threading
from pathlib import Path

from PySide6.QtCore import Qt, QTimer, QUrl
from PySide6.QtGui import QCursor, QFontDatabase, QGuiApplication
from PySide6.QtQml import QQmlApplicationEngine

from .bridge import CHROMEOS_UA, YOUTUBE_MOBILE_UA, YOUTUBE_TV_UA, Bridge
from .core import config, log as logsetup
from .core.commands import Dispatcher
from .core.ipc import IPCClient, IPCServer
from .core.net import NetworkMonitor
from .services.alarms import AlarmService
from .services.apps import AppService
from .services.calendar import CalendarService
from .services.tasks import TasksService
from .services.share import ShareServer
from .services.buses import BusService
from .services.encoders import EncoderService
from .services.lyrics import LyricsService
from .services.spotify import SpotifyService
from .services.tuya import TuyaService
from .services.homeassistant import HomeAssistantService
from .services.volume import VolumeService
from .services.weather import WeatherService

HERE = Path(__file__).resolve().parent
PAGES = ["clock", "music", "lyrics", "rooms", "buses", "watch", "calendar", "tasks", "alarms", "focus", "wardrobe"]


def _init_web_engine(log):
    """Built-in web player (YouTube, Netflix, Disney+). Must run before QGuiApplication.
    Points Qt's web engine at the Widevine library that Chromium's package installed."""
    import glob
    flags = os.environ.get("QTWEBENGINE_CHROMIUM_FLAGS", "")
    found = sorted(glob.glob("/opt/WidevineCdm/_platform_specific/*/libwidevinecdm.so")
                   + glob.glob("/usr/lib/chromium*/WidevineCdm/_platform_specific/*/libwidevinecdm.so"))
    if found and "--widevine-path" not in flags:
        flags += f" --widevine-path={found[0]}"
    flags += " --autoplay-policy=no-user-gesture-required"
    # Use the Pi's GPU for drawing pages (it's often switched off by default on ARM).
    flags += " --ignore-gpu-blocklist --enable-gpu-rasterization --enable-zero-copy"
    os.environ["QTWEBENGINE_CHROMIUM_FLAGS"] = flags.strip()
    try:
        from PySide6.QtWebEngineQuick import QtWebEngineQuick
        QtWebEngineQuick.initialize()
        log.info("web engine ready (widevine: %s)", "yes" if found else "no")
        return True
    except Exception as exc:
        log.warning("built-in web player unavailable (%s); video apps will use Chromium", exc)
        return False


def make_rooms(cfg, net):
    """Home Assistant or Tuya, per [rooms] provider (auto: Home Assistant once it's set up)."""
    from .core.config import read_env_file
    provider = str(cfg["rooms"].get("provider", "auto")).lower()
    if provider == "auto":
        ha = cfg["homeassistant"]
        has_token = bool(ha.get("token") or read_env_file(ha["env_file"]).get("HA_TOKEN"))
        provider = "homeassistant" if has_token else "tuya"
    import logging
    logging.getLogger("ori").info("rooms: using %s", provider)
    if provider == "homeassistant":
        return HomeAssistantService(cfg["homeassistant"], net)
    return TuyaService(cfg["tuya"], net)


def main():
    cfg = config.load()
    log = logsetup.setup("ori", cfg["logging"]["debug"])
    log.info("Ori starting")

    os.environ.setdefault("QT_QUICK_CONTROLS_STYLE", "Basic")
    web_ok = _init_web_engine(log)
    app = QGuiApplication(sys.argv)
    if not cfg["display"].get("show_cursor", False):
        # It's a touchscreen: never show the mouse pointer over Ori.
        app.setOverrideCursor(QCursor(Qt.BlankCursor))
    app.setApplicationName("Ori")
    app.setOrganizationName("Softline Studios")
    for font in (HERE / "qml" / "fonts").glob("*.ttf"):
        QFontDatabase.addApplicationFont(str(font))

    wanted = cfg["display"].get("clock_font", "Fredoka")
    if wanted not in QFontDatabase.families():
        log.warning("clock font %s not installed (run tools/fetch_fonts.sh); using Nunito", wanted)
        cfg["display"]["clock_font"] = "Nunito"

    # Built-in browser profile, made here (not in QML) so Ori can put a sign-in into it.
    web_profile = None
    if web_ok:
        try:
            from PySide6.QtWebEngineQuick import QQuickWebEngineProfile
            web_profile = QQuickWebEngineProfile(app)
            web_profile.setStorageName("ori-watch")
            try:
                web_profile.setOffTheRecord(False)
            except AttributeError:
                pass
            web_profile.setPersistentCookiesPolicy(QQuickWebEngineProfile.PersistentCookiesPolicy.ForcePersistentCookies)
            web_profile.setHttpCacheType(QQuickWebEngineProfile.HttpCacheType.DiskHttpCache)
        except Exception as exc:
            log.warning("couldn't make the web profile in Python (%s); sign-in copy won't be available", exc)
            web_profile = None

    net = NetworkMonitor()
    net.start()
    commands = Dispatcher()
    bridge = Bridge(cfg, commands)
    if config.LOAD_ERROR:
        QTimer.singleShot(4000, lambda: bridge.toast.emit("Settings file has a mistake; using defaults"))

    spotify = SpotifyService(cfg["spotify"], net)
    lyrics = LyricsService(net)
    weather = WeatherService(cfg["location"], net)
    calendar = CalendarService(cfg["calendar"], net)
    tasks = TasksService(cfg["tasks"], net)
    buses = BusService(cfg["buses"], net)
    buses.changed.connect(lambda data: bridge.set("buses", data))
    from .services.photos import Photos
    photos = Photos(cfg["share"], bridge)
    # ---------- wardrobe: the AI goes through the voice service (one AI path for Ori) ----------
    from .services.wardrobe import AICutout, Wardrobe
    ai_link = IPCClient(config.RUNTIME_DIR / "ori-voice.sock", timeout=45)

    def wardrobe_ai(messages, vision=False):
        r = ai_link.command("ai", messages=messages, vision=vision)
        return r.get("text") if r.get("ok") else None

    def weather_text():
        w = bridge._weather or {}
        if w.get("temp") is None:
            return ""
        return (f"{w.get('label', '')}, {w['temp']}°C (high {w.get('high', w['temp'])}°C), "
                f"{w.get('rain', 0)}% chance of rain").strip(", ")
    wardrobe = Wardrobe(bridge, ai=wardrobe_ai, weather=weather_text, cutter=AICutout(cfg.get("wardrobe", {})))
    share = ShareServer(cfg["share"], bridge, photos, wardrobe)   # noqa: F841 (keeps the server alive)
    photo_timer = QTimer()
    photo_timer.setInterval(max(1, int(cfg["display"].get("photo_minutes", 10))) * 60000)
    photo_timer.timeout.connect(photos.rotate)
    photo_timer.start()
    rooms = make_rooms(cfg, net)
    alarms = AlarmService(cfg["audio"])
    volume = VolumeService(cfg["audio"].get("volume_max", 100))
    # Start at the volume you last used (saved by the volume service); start_volume is only
    # for the very first start. A little later, so the echo canceller (made by the voice
    # service) exists first.
    try:
        last = int((config.STATE_DIR / "volume").read_text().strip())
    except (OSError, ValueError):
        last = 0
    first = last if last > 0 else int(cfg["audio"].get("start_volume", 0) or 0)
    if first > 0:
        log.info("volume: starting at %d%s", first, " (last used)" if last > 0 else "")
        QTimer.singleShot(8000, lambda: volume.set(first))
    apps = AppService(cfg["apps"], builtin_ok=web_ok)
    knobs = EncoderService(cfg["encoders"]["port"], cfg["encoders"]["baud"])
    voice = IPCClient(config.RUNTIME_DIR / "ori-voice.sock", timeout=2)

    # ---------- services -> bridge ----------
    def on_track(state):
        bridge.set("nowPlaying", state)
        if state.get("title"):
            lyrics.request(state)
    spotify.changed.connect(on_track)
    spotify.status.connect(lambda s: bridge.set("spotifyStatus", s))

    def on_browsed(view, data):
        b = dict(bridge._browse)
        b[view] = data
        b["loading"] = "" if b.get("loading") == view else b.get("loading", "")
        bridge.set("browse", b)
    spotify.browsed.connect(on_browsed)

    def browse(view, query="", uri=""):
        b = dict(bridge._browse)
        b["loading"] = view
        bridge.set("browse", b)
        args = {"query": query} if view == "search" else {"uri": uri} if view == "detail" else {}
        spotify.browse(view, **args)
        return ""

    def on_lyrics(key, lines, status):
        bridge.set("lyrics", lines)
        bridge.set("lyricsStatus", status)
    lyrics.ready.connect(on_lyrics)

    weather.changed.connect(lambda w: bridge.set("weather", w))

    def on_calendar(events, status):
        bridge.set("events", events)
        bridge.set("calendarStatus", status)
    calendar.changed.connect(on_calendar)

    def on_tasks(items, status):
        bridge.set("tasks", items)
        bridge.set("tasksStatus", status)
    tasks.changed.connect(on_tasks)
    bridge.set("tasks", tasks.items)

    def on_rooms(devices, scenes, status):
        bridge.set("devices", devices)
        bridge.set("scenes", scenes)
        bridge.set("roomsStatus", status)
    rooms.changed.connect(on_rooms)

    def on_alarms(a, t):
        bridge.set("alarms", a)
        bridge.set("timers", t)
    alarms.changed.connect(on_alarms)
    alarms._emit()

    def on_ring(info):
        bridge.set("ringing", info)
        if info and not info.get("music"):
            spotify.duck_for_voice()
        if not info:
            wake_fade.stop()
    alarms.ringing.connect(on_ring)

    # ---------- wake up to music: start quiet, fade up; chime if Spotify can't play ----------
    audio_cfg = cfg["audio"]
    wake_fade = QTimer()
    wake_fade.setInterval(2000)
    wake = {"target": 60, "step": 1.0, "level": 10.0}

    def fade_up():
        wake["level"] = min(wake["target"], wake["level"] + wake["step"])
        volume.set(int(wake["level"]))
        if wake["level"] >= wake["target"]:
            wake_fade.stop()
    wake_fade.timeout.connect(fade_up)

    def on_music_wake(music):
        start = int(audio_cfg.get("wake_start_volume", 12))
        wake["target"] = max(start + 5, volume.level if volume.level >= 25 else int(audio_cfg.get("start_volume", 60) or 60))
        wake["level"] = float(start)
        wake["step"] = (wake["target"] - start) / max(1, int(audio_cfg.get("wake_fade_seconds", 90)) / 2)
        volume.set(start)
        wake_fade.start()
        q = "" if music in ("liked", "liked songs") else music
        kind = "liked" if not q else "playlist"     # a whole playlist, not a single song
        threading.Thread(target=lambda: log.info("wake-up music: %s", spotify.play_request(q, kind, True)),
                         daemon=True).start()

        def check():
            if alarms.active and not spotify.state.get("playing"):
                log.warning("wake-up music didn't start; using the chime")
                wake_fade.stop()
                volume.set(wake["target"])
                alarms.start_chime()
        QTimer.singleShot(int(audio_cfg.get("wake_music_timeout", 25)) * 1000, check)
    alarms.music_wake.connect(on_music_wake)

    def on_dismissed(was):
        if was.get("music"):
            wake_fade.stop()
            if volume.level < wake["target"]:
                volume.set(wake["target"])
        # A morning alarm: Jarvis gives you the day's briefing once you've stopped it.
        if was.get("kind") == "alarm" and audio_cfg.get("alarm_briefing", True) and dt.datetime.now().hour < 12:
            threading.Thread(target=lambda: voice.command("briefing"), daemon=True).start()
    alarms.dismissed.connect(on_dismissed)
    alarms_snooze = alarms.snooze

    def snooze_and_pause():
        music = alarms.active.get("music") if alarms.active else ""
        ok = alarms_snooze()
        if ok and music:
            wake_fade.stop()
            spotify.pause()
        return ok
    alarms.snooze = snooze_and_pause

    def on_volume(level, muted):
        bridge.set("volume", level)
        bridge.set("muted", muted)
        bridge.volumeTouched.emit()
    volume.changed.connect(on_volume)
    bridge.set("volume", volume.level)

    def on_app(name, mode, url):
        ua = cfg["apps"].get(name + "_agent") \
            or {"youtube_tv": YOUTUBE_TV_UA, "youtube": YOUTUBE_MOBILE_UA}.get(name, "") \
            or cfg["apps"].get("user_agent") or CHROMEOS_UA
        bridge.set("webAgent", ua)      # set before the page loads
        bridge.set("appUrl", url)
        bridge.set("appMode", mode)
        bridge.set("app", name)
        if name:
            spotify.pause()
    apps.changed.connect(on_app)
    if web_profile is not None:
        bridge.webAgentChanged.connect(lambda: web_profile.setHttpUserAgent(bridge._webAgent))
        web_profile.setHttpUserAgent(bridge._webAgent)

    def on_signin_done(folder):
        from .services import cookie_import
        if web_profile is None:
            bridge.toast.emit("This Qt can't take the sign-in; use YouTube TV")
            return
        try:
            cookies = cookie_import.read_cookies(folder)
            n = cookie_import.push_to_profile(web_profile, cookies)
            log.info("copied %d Google/YouTube cookies into Ori's browser", n)
            if any(c["name"] in ("SID", "__Secure-3PSID", "SAPISID") for c in cookies):
                bridge.toast.emit("Signed in. Opening YouTube…")
                QTimer.singleShot(800, lambda: apps.open("youtube"))
            else:
                bridge.toast.emit("No Google sign-in found. Did you finish signing in?")
        except Exception as exc:
            log.exception("sign-in copy failed")
            bridge.toast.emit("Couldn't copy the sign-in: " + str(exc)[:60])
    apps.signin_done.connect(on_signin_done)
    bridge.set("appsStatus", {**apps.status(), "touchpad": bool(cfg["apps"].get("youtube_touchpad", False)),
                              "swipe_px": int(cfg["apps"].get("swipe_px", 70)),
                              "max_width": int(cfg["apps"].get("max_width", 1280)),
                              "max_height": int(cfg["apps"].get("max_height", 720)),
                              "max_fps": int(cfg["apps"].get("max_fps", 30))})

    # ---------- knobs ----------
    step = int(cfg["encoders"].get("volume_step", 3))

    clicks_needed = max(1, int(cfg["encoders"].get("clicks_per_step", 2)))
    pending = {1: 0, 2: 0}

    def on_turn(k, direction):
        if k == 3:
            volume.step(direction * step)
            return
        # Knobs 1 and 2 only act every few clicks, so they're less twitchy.
        if pending[k] and (pending[k] > 0) != (direction > 0):
            pending[k] = 0                 # changed direction: start counting again
        pending[k] += direction
        if abs(pending[k]) < clicks_needed:
            return
        pending[k] = 0
        if apps.current:
            if bridge._appMode == "builtin":
                # Knobs as a TV remote: knob 1 = up/down, knob 2 = left/right.
                bridge.webKey.emit(("Down" if direction > 0 else "Up") if k == 1 else ("Right" if direction > 0 else "Left"))
            return
        else:
            bridge.knob.emit(k, "turn", direction)

    def on_press(k):
        if k == 1 and apps.current:
            apps.close()          # knob 1 always brings Ori back from a video app
            return
        if apps.current:
            if k == 2 and bridge._appMode == "builtin":
                bridge.webKey.emit("Enter")       # select, like OK on a remote
            elif k == 2:
                apps.toggle_keyboard()            # Chromium: show/hide the on-screen keyboard
            return
        if bridge._ringing:
            alarms.snooze() if k in (1, 2) else alarms.dismiss()
            return
        if k == 3:
            spotify.play_pause()
        else:
            bridge.knob.emit(k, "press", 0)

    def on_hold(k):
        if k == 2 and apps.current and bridge._appMode == "builtin":
            bridge.webKey.emit("Back")            # hold knob 2 = back inside the app
            return
        if k == 3:
            if bridge._ringing:
                alarms.dismiss()
            else:
                commands.dispatch("voice.talk")

    knobs.turn.connect(on_turn)
    knobs.press.connect(on_press)
    knobs.hold.connect(on_hold)
    knobs.combo.connect(bridge.powerMenu)
    knobs.connected.connect(lambda ok: bridge.set("knobs", ok))

    # ---------- commands (touch, knobs, voice all use these) ----------
    r = commands.register
    r("music.play_pause", spotify.play_pause)
    r("music.play", spotify.play)
    r("music.pause", spotify.pause)
    r("music.next", spotify.next)
    r("music.previous", spotify.previous)
    r("music.seek", lambda ms: spotify.seek(ms))
    r("music.search", lambda query: spotify.play_request(query))
    r("music.request", lambda query="", kind="", shuffle=None: spotify.play_request(query, kind, shuffle))
    r("music.shuffle", lambda on=True: spotify.set_shuffle(on) or ("Shuffle on." if on else "Shuffle off."))
    r("music.what", spotify.describe)
    r("music.dj_start", lambda mood="": spotify.dj_start(mood))
    spotify.djChanged.connect(lambda on: bridge.call_in_ui(lambda: bridge.set("djOn", bool(on))))

    def dj_button(mood=""):
        """The Music page's Jarvis DJ button: on (Jarvis opens the set and talks between songs) / off."""
        if spotify.dj.get("on"):
            return spotify.dj_stop()
        if voice.command("dj", mood=mood).get("ok"):
            return ""
        res = spotify.dj_start(mood)        # the voice service is down: the music still plays, just no talking
        return res.get("say") or "DJ mode on."
    r("music.dj", dj_button)
    r("music.dj_stop", spotify.dj_stop)
    r("music.dj_state", spotify.dj_state)
    # For the voice service: is Ori itself making sound (echo cancellation removes it)?
    r("audio.state", lambda: {"say": "", "music": bool(spotify.state.get("playing")), "video": bool(bridge._app)})
    r("spotify.browse", browse)
    r("spotify.reload", lambda: setattr(spotify, "_client", None) or "")
    r("spotify.play", lambda uri, context_uri="", uris=None: spotify.play_uri(uri, context_uri, uris))
    r("spotify.queue", lambda uri: spotify.queue_uri(uri))
    r("spotify.shuffle", lambda on=True: spotify.set_shuffle(on))
    r("music.duck", spotify.duck_for_voice)
    r("music.resume", spotify.resume_after_voice)

    r("volume.up", lambda: volume.step(10))
    r("volume.down", lambda: volume.step(-10))
    r("volume.set", lambda level: volume.set(level))
    r("volume.mute", volume.toggle_mute)

    r("lights.on", lambda: rooms.all_lights(True))
    r("lights.off", lambda: rooms.all_lights(False))
    r("scene.named", lambda name: rooms.scene_by_name(name))
    r("scene.run", lambda id: rooms.run_scene(id))
    r("device.toggle", lambda id: rooms.toggle(id))
    r("device.brightness", lambda id, percent: rooms.set_brightness(id, percent))
    r("device.named", lambda name, on: rooms.device_by_name(name, on) or f"I couldn't find {name}.")
    r("rooms.refresh", rooms.refresh)

    r("alarm.add", lambda time, days=None, label="", date="", music="": alarms.add(time, days, label, date, music))
    r("alarm.update", lambda id, **f: alarms.update(id, **f))
    r("alarm.remove", lambda id: alarms.remove(id))
    r("alarm.toggle", lambda id: alarms.toggle(id))
    r("alarm.next", alarms.next_alarm_text)
    r("alarm.dismiss", lambda: "Okay." if alarms.dismiss() else "Nothing is ringing.")
    r("alarm.snooze", lambda: "Snoozing." if alarms.snooze() else "Nothing is ringing.")
    r("timer.start", lambda seconds, label="": alarms.start_timer(seconds, label))
    r("timer.cancel", lambda id="": alarms.cancel_timer(id))

    r("app.open", lambda name: apps.open(name))
    r("app.close", apps.close)
    r("app.signin", apps.signin)
    r("web.type", lambda text: bridge.call_in_ui(lambda: bridge.type_text(text)) or "")
    r("web.key", lambda name: bridge.call_in_ui(lambda: bridge.press_key(name)) or "")
    def focus(action):
        bridge.focusCommand.emit(action)
        if action in ("start", "break"):
            bridge.go("focus")
        return {"start": "Focus time. 25 minutes.", "pause": "Paused.", "stop": "Stopped.",
                "break": "Taking a break."}.get(action, "")
    r("focus.start", lambda: focus("start"))
    r("focus.pause", lambda: focus("pause"))
    r("focus.stop", lambda: focus("stop"))
    r("focus.break", lambda: focus("break"))
    r("focus.garden", lambda: (bridge.go("focus"), bridge.focusCommand.emit("garden"), "")[2])

    def chime(name="chime"):
        import shutil as _sh
        path = HERE / "assets" / f"{name}.wav"
        player = _sh.which("pw-play") or _sh.which("paplay")
        if player and path.exists():
            subprocess.Popen([player, str(path)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return ""
    r("sound.chime", chime)
    r("weather.now", weather.describe)
    r("calendar.today", calendar.today_summary)
    r("calendar.day", lambda offset=0: calendar.day_summary(offset))
    r("calendar.refresh", calendar.refresh)
    r("tasks.refresh", tasks.refresh)
    r("bus.select", lambda index: buses.select(index))
    r("bus.refresh", buses.refresh)
    r("bus.next", lambda place="": buses.next_bus(place))
    r("bus.watch", lambda place="", minutes=45: buses.watch(place, minutes))

    def bus_nudge(text):
        bridge.toast.emit(text)
        if cfg["buses"].get("nudge_voice", True):
            voice.command("say", text=text)
    buses.nudge = bus_nudge
    r("tasks.done", lambda id, done=True: tasks.set_done(id, done))
    r("tasks.add", lambda name, due="": tasks.add(name, due))
    r("tasks.list", lambda which="today": tasks.summary(which))
    r("tasks.complete", lambda name: tasks.complete_by_name(name))
    r("calendar.month", lambda year, month: calendar.show_month(year, month))
    r("time.now", lambda: "It's " + dt.datetime.now().strftime("%-I:%M %p") + ".")
    r("date.today", lambda: "Today is " + dt.datetime.now().strftime("%A, %-d %B") + ".")

    def go(page):
        page = page if page in PAGES else "clock"
        bridge.go(page)
        return ""
    r("ui.page", go)
    r("ui.theme", lambda mode="toggle": bridge.set_theme(mode))
    r("ui.night", lambda mode="toggle": bridge.set_night(mode))
    r("ui.palette", lambda name: bridge.set("palette", name))

    def wallpaper(mode="next"):
        modes = ["auto", "photo", "soft", "forest", "album", "off"]
        if mode == "next":
            mode = modes[(modes.index(bridge._wallpaper) + 1) % len(modes)] if bridge._wallpaper in modes else "auto"
        if mode not in modes:
            return "I don't know that wallpaper."
        photos.refresh()
        bridge.set("wallpaper", mode)
        if mode != "off" and bridge._style != "glass":
            bridge.set("style", "glass")          # a wallpaper only shows in the Liquid Glass theme
        no_photos = f"Add some photos first: on your phone, open {photos.address}, code {photos.code}."
        return {"auto": "Your photos, or soft colours if there aren't any.", "soft": "Soft colour wallpaper.",
                "album": "Album art wallpaper.", "forest": "Forest wallpaper.",
                "photo": "Your photos." if bridge._wallpaperPhoto else no_photos,
                "off": "Wallpaper off."}[mode]
    r("ui.wallpaper", wallpaper)

    def photo(name="", action="pick"):
        if action == "delete":
            return photos.delete(name)
        if action == "next":
            photos.next()
            return ""
        if bridge._wallpaper not in ("photo", "auto"):
            wallpaper("photo")
        if bridge._style != "glass":
            bridge.set("style", "glass")
        return photos.pick(name)
    r("ui.photo", photo)

    # wardrobe: touch, knobs and voice all come through these
    r("wardrobe.shuffle", wardrobe.shuffle)
    r("wardrobe.cycle", lambda cat, dir=1: wardrobe.cycle(cat, int(dir)))
    r("wardrobe.lock", lambda cat: wardrobe.lock(cat))
    r("wardrobe.put", lambda id: wardrobe.put(id))
    r("wardrobe.resize", lambda id, scale=None, by=None: wardrobe.resize(id, scale, by))
    r("wardrobe.style", lambda vibe="": wardrobe.style(vibe))
    r("wardrobe.apply", lambda ids=None, reason="": {"ok": True, "applied": wardrobe.apply(ids or [], reason),
                                                     "say": f"How about {wardrobe.describe()}?"})
    r("wardrobe.closet", wardrobe.closet_for_ai)
    r("wardrobe.looks", lambda looks=None: {"ok": True, "applied": wardrobe.set_looks(looks or []),
                                            "say": f"How about {wardrobe.describe()}?"})
    r("wardrobe.look", lambda dir=1: wardrobe.look(int(dir)))
    r("wardrobe.check", wardrobe.check_outfit)
    r("wardrobe.check_payload", wardrobe.check_payload)
    r("wardrobe.check_result", lambda text="": wardrobe.set_check(text))
    r("wardrobe.check_apply", wardrobe.check_apply)
    r("wardrobe.save", wardrobe.save_look)
    r("wardrobe.wear", lambda index: wardrobe.wear(index))
    r("wardrobe.unsave", lambda index: wardrobe.unsave(index))
    r("wardrobe.delete", lambda id: wardrobe.delete(id))
    r("wardrobe.starter", lambda: wardrobe.add_starter())
    r("wardrobe.today", lambda: f"Today's look: {wardrobe.describe()}.")
    r("wardrobe.help", lambda: f"On your phone, open {photos.address.replace('/photos', '/wardrobe')} "
                               f"and type the code {photos.code}.")
    r("ui.photo_help", lambda: f"On your phone, open {photos.address} and type the code {photos.code}. "
                               "It's also under Background when you long-press the clock.")

    def style(mode="toggle"):
        if mode == "toggle":
            mode = "bubble" if bridge._style == "glass" else "glass"
        if mode not in ("bubble", "glass"):
            return "I only know the bubble and liquid glass themes."
        bridge.set("style", mode)
        return "Liquid Glass theme." if mode == "glass" else "Bubble theme."
    r("ui.style", style)
    r("ui.apps", lambda: bridge.showApps.emit() or "")

    faces = {"bubble": "Bubble", "stack": "Stacked", "minimal": "Minimal", "analog": "Analogue"}
    fonts = {"Fredoka": "Bubbly", "Nunito": "Rounded", "Inter": "Clean", "Anton": "Tall", "Instrument Serif": "Elegant"}

    def clock_face(face="", key="", value=None, font=""):
        """The clock face editor and voice: face (or "next"), font, or any one option by key."""
        f = dict(bridge._clockFace)
        say = ""
        if face:
            names = list(faces)
            if face == "next":
                face = names[(names.index(f.get("face")) + 1) % len(names)] if f.get("face") in names else "bubble"
            face = {"analogue": "analog", "stacked": "stack", "standby": "bubble", "bubbly": "bubble",
                    "simple": "minimal", "digital": "bubble"}.get(face, face)
            if face not in faces:
                return "I know the bubble, stacked, minimal and analogue clock faces."
            f["face"], say = face, faces[face] + " clock."
        if font:
            match = next((k for k, v in fonts.items() if font.casefold() in (k.casefold(), v.casefold())), None)
            if not match:
                return "I know the bubbly, rounded, clean, tall and elegant fonts."
            f["font"], say = match, fonts[match] + " font."
        if key in ("size",) and value is not None:
            f[key] = max(0.6, min(1.3, float(value)))
        elif key in ("colour",) and value in ("palette", "mono"):
            f[key] = value
        elif key in ("seconds", "h24", "date", "weather", "widgets", "motion"):
            f[key] = (not f.get(key)) if value is None else bool(value)
        bridge.set("clockFace", f)
        return say
    r("ui.clockface", clock_face)

    def customise_clock():
        bridge.go("clock")
        QTimer.singleShot(350, bridge.customiseClock.emit)
        return ""
    r("ui.customise", customise_clock)
    styles = ["stage", "collage", "playful", "type"]

    def lyrics_style(name="next"):
        name = {"poster": "stage", "music video": "stage"}.get(name, name)
        if name in ("next", "previous"):
            i = styles.index(bridge._lyricsStyle) if bridge._lyricsStyle in styles else 0
            name = styles[(i + (1 if name == "next" else -1)) % len(styles)]
        if name not in styles:
            return f"I don't know a {name} style."
        bridge.set("lyricsStyle", name)
        return ""
    r("ui.lyrics_style", lyrics_style)
    names = {"plain": "Plain", "cassette": "Cassette", "mic": "Mic", "cover": "Album art", "mine": "My photos"}

    def lyrics_backdrop(name="next"):
        photos = bridge.scan_backdrops()
        backdrops = ["plain"] + [k for k in ("cassette", "mic") if photos[k]] + ["cover"] + (["mine"] if photos["mine"] else [])
        if name == "next":
            cur = bridge._lyricsBackdrop
            name = backdrops[(backdrops.index(cur) + 1) % len(backdrops)] if cur in backdrops else "plain"
        if name not in backdrops:
            return f"No {name} photos yet. Run ori/tools/fetch_backdrops.sh on the Pi."
        bridge.set("lyricsBackdrop", name)
        bridge.toast.emit("Background: " + names[name])
        return ""
    r("ui.lyrics_backdrop", lyrics_backdrop)
    r("ui.lyrics_artwork", lambda on=None: bridge.set("lyricsArtwork", (not bridge._lyricsArtwork) if on is None else bool(on)))
    r("ui.toast", lambda text: bridge.toast.emit(text))
    def system(action):
        cmdline = {"restart": ["systemctl", "--user", "restart", "ori-ui.service"],
                   "reboot": ["systemctl", "reboot"],
                   "shutdown": ["systemctl", "poweroff"]}[action]
        subprocess.Popen(cmdline)
        return ""
    r("system.restart", lambda: system("restart"))
    r("system.reboot", lambda: system("reboot"))
    r("system.shutdown", lambda: system("shutdown"))
    r("voice.talk", lambda: voice.command("talk"))
    r("voice.cancel", lambda: voice.command("cancel"))

    # ---------- voice service events ----------
    def on_voice_event(msg):
        def apply():
            state = msg.get("state", "idle")
            bridge.set("voice", {k: v for k, v in msg.items() if k != "event"})
            if state in ("listening", "speaking"):
                spotify.duck_for_voice()
            elif state == "idle":
                spotify.resume_after_voice()
        bridge.call_in_ui(apply)

    class UIDispatch:
        dispatch = staticmethod(bridge.dispatch_from_any_thread)

    server = IPCServer(config.SOCKET_PATH, UIDispatch, on_voice_event)
    server.start()

    # ---------- QML ----------
    try:                                   # bake the glass shader (first start after an update)
        from ori.core import shaders
        shaders.compile_all()
    except Exception as exc:
        log.warning("shaders: %s", exc)
    engine = QQmlApplicationEngine()
    engine.warnings.connect(lambda ws: [log.warning("QML: %s", w.toString()) for w in ws])
    engine.rootContext().setContextProperty("ori", bridge)
    engine.rootContext().setContextProperty("webEngineAvailable", web_ok)
    engine.rootContext().setContextProperty("pyProfile", web_profile)
    engine.addImportPath(str(HERE / "qml"))
    engine.load(QUrl.fromLocalFile(str(HERE / "qml" / "Main.qml")))
    if not engine.rootObjects():
        log.error("QML failed to load")
        return 1

    signal.signal(signal.SIGTERM, lambda *_: app.quit())
    signal.signal(signal.SIGINT, lambda *_: app.quit())
    tick = QTimer()          # lets Python see Ctrl+C / SIGTERM while Qt runs
    tick.start(500)
    tick.timeout.connect(lambda: None)
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
