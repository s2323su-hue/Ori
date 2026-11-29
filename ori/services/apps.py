"""Streaming apps (YouTube, Netflix, Disney+).

By default they play inside Ori, in its built-in web engine (with Widevine for
Netflix and Disney+). Any app can be switched to full-screen Chromium instead
in ori.toml:  [apps] chromium = ["netflix"]
Knob 1 press, the voice command "close", or app.close brings Ori back.

Needs:  sudo apt install chromium libwidevinecdm0
(on older Raspberry Pi OS the package is chromium-browser)
"""
import logging
import os
import shutil
import signal
import subprocess
import threading
from pathlib import Path

from PySide6.QtCore import QObject, Signal

from ..core.config import DATA_DIR, STATE_DIR

log = logging.getLogger("apps")

APPS = {
    "youtube":    {"name": "YouTube",    "url": "https://m.youtube.com/"},       # phone-style, scrolls
    "youtube_tv": {"name": "YouTube TV", "url": "https://www.youtube.com/tv"},   # TV app, QR sign-in
    "netflix": {"name": "Netflix", "url": "https://www.netflix.com/browse"},
    "disney":  {"name": "Disney+", "url": "https://www.disneyplus.com/home"},
}
WIDEVINE_PATHS = ["/opt/WidevineCdm", "/usr/lib/chromium/WidevineCdm", "/usr/lib/chromium-browser/WidevineCdm"]


SIGNIN_URL = ("https://accounts.google.com/ServiceLogin?service=youtube&passive=true"
              "&continue=https%3A%2F%2Fm.youtube.com%2F")


class AppService(QObject):
    changed = Signal(str, str, str)   # app id ("" when closed), mode ("builtin" | "chromium"), url
    signin_done = Signal(str)         # Chromium profile folder to copy the sign-in from

    def __init__(self, cfg, builtin_ok=True):
        super().__init__()
        self.cfg = cfg
        self.builtin_ok = builtin_ok
        self.proc = None
        self.current = ""
        self.browser = shutil.which("chromium") or shutil.which("chromium-browser")
        self.profile = DATA_DIR / "browser"      # keeps you signed in between launches
        self.profile.mkdir(parents=True, exist_ok=True)
        self.signin_profile = DATA_DIR / "signin-browser"
        self._kb = None
        self._signing_in = False

    def status(self):
        drm = any(Path(p).exists() for p in WIDEVINE_PATHS)
        return {"browser": bool(self.browser) or self.builtin_ok, "drm": drm}

    def open(self, app):
        app = app.lower().replace("+", "").replace("plus", "").strip()
        app = {"youtube tv": "youtube_tv", "youtubetv": "youtube_tv", "disney plus": "disney",
               "disney ": "disney"}.get(app, app).replace(" ", "")
        if app not in APPS:
            return f"I don't know {app}."
        self.close()
        url = self.cfg.get(app + "_url") or APPS[app]["url"]
        if self.builtin_ok and app not in self.cfg.get("chromium", []):
            self.current = app
            self.changed.emit(app, "builtin", url)
            return f"Opening {APPS[app]['name']}."
        if not self.browser:
            return "Chromium isn't installed. Run: sudo apt install chromium libwidevinecdm0"
        cmd = [
            self.browser,
            f"--app={url}",
            "--start-fullscreen" if self.cfg.get("chromium_fullscreen", True) else "--start-maximized",
            f"--user-data-dir={self.profile}",
            "--ozone-platform=wayland",
            "--enable-features=UseOzonePlatform",
            "--no-first-run",
            "--noerrdialogs",
            "--disable-session-crashed-bubble",
            "--autoplay-policy=no-user-gesture-required",
            "--force-device-scale-factor=" + str(self.cfg.get("zoom", 1.0)),
            "--touch-events=enabled",
            "--enable-wayland-ime", "--wayland-text-input-version=3",   # on-screen keyboard
        ]
        cmd += self.cfg.get("extra_flags", [])    # e.g. ["--disable-gpu"] if the screen stays white
        ua = self.cfg.get(app + "_agent") or self.cfg.get("user_agent")
        # Netflix/Disney+ in Chromium: keep Chromium's own identity. Raspberry Pi's
        # Chromium + libwidevinecdm0 is what Netflix supports; pretending to be a
        # Chromebook made Netflix ask for protection the Pi doesn't have (E100).
        if ua:   # some services are fussy about Linux on ARM
            cmd.append(f"--user-agent={ua}")
        log.info("opening %s", app)
        logfile = open(STATE_DIR / "chromium.log", "w")   # Chromium's own messages, for troubleshooting
        logfile.write(" ".join(cmd) + "\n\n"); logfile.flush()
        self.proc = subprocess.Popen(cmd, stdout=logfile, stderr=subprocess.STDOUT, start_new_session=True)
        logfile.close()
        self.current = app
        self._keyboard(True, visible=False)      # knob 2 shows it when you need to type
        self.changed.emit(app, "chromium", url)
        threading.Thread(target=self._watch, args=(self.proc,), daemon=True).start()
        return f"Opening {APPS[app]['name']}."

    def _keyboard(self, on, visible=True):
        """On-screen keyboard for Chromium (Ori's own can't show over it).
        Uses wvkbd, which simply appears at the bottom of the screen; falls back to
        Squeekboard. Knob 2 shows/hides it while Chromium is open."""
        if not on:
            if self._kb is not None:
                try:
                    self._kb.terminate()
                except Exception:
                    pass
                self._kb = None
            return
        if self._kb is not None and self._kb.poll() is None:
            return
        # The Pi's own keyboard (Squeekboard) pops up by itself when a text box is
        # tapped; if it's running, don't start a second keyboard.
        if subprocess.run(["pgrep", "-x", "squeekboard"], capture_output=True).returncode == 0:
            return
        wv = shutil.which("wvkbd-mobintl") or shutil.which("wvkbd")
        if wv:
            args = [wv, "-L", str(int(self.cfg.get("keyboard_height", 300)))]
            if not visible:
                args.append("--hidden")
            self._kb = subprocess.Popen(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
            self._kb_kind = "wvkbd"
        elif shutil.which("squeekboard"):
            if subprocess.run(["pgrep", "-x", "squeekboard"], capture_output=True).returncode != 0:
                self._kb = subprocess.Popen(["squeekboard"], stdout=subprocess.DEVNULL,
                                            stderr=subprocess.DEVNULL, start_new_session=True)
                self._kb_kind = "squeekboard"
        else:
            log.warning("no on-screen keyboard installed (sudo apt install wvkbd)")

    def toggle_keyboard(self):
        """Knob 2 in Chromium: leave/enter full-screen (F11) so an on-screen keyboard
        isn't covered, and make sure a keyboard is available."""
        if self.current != "signin" and self.cfg.get("chromium_fullscreen", True) and shutil.which("wtype"):
            subprocess.run(["wtype", "-k", "F11"], timeout=5, check=False)
        if subprocess.run(["pgrep", "-x", "squeekboard"], capture_output=True).returncode == 0:
            return ""    # Squeekboard shows itself when you tap a text box
        if self._kb is None or self._kb.poll() is not None:
            self._kb = None
            self._keyboard(True, visible=True)
            return "Keyboard."
        if getattr(self, "_kb_kind", "") == "wvkbd":
            os.kill(self._kb.pid, signal.SIGRTMIN)      # wvkbd: show/hide
        return ""

    def signin(self):
        """Open real Chromium on Google's sign-in page. When it's closed, Ori copies the
        sign-in into its own YouTube (Google blocks signing in inside Ori directly)."""
        if not self.browser:
            return "Chromium isn't installed. Run: sudo apt install chromium"
        self.close()
        self.signin_profile.mkdir(parents=True, exist_ok=True)
        cmd = [self.browser, f"--app={SIGNIN_URL}", "--start-maximized",
               f"--user-data-dir={self.signin_profile}",
               "--password-store=basic",                 # cookies readable by Ori afterwards
               "--ozone-platform=wayland", "--enable-features=UseOzonePlatform",
               "--no-first-run", "--noerrdialogs", "--touch-events=enabled",
               "--enable-wayland-ime", "--wayland-text-input-version=3"]
        logfile = open(STATE_DIR / "chromium.log", "w")
        self.proc = subprocess.Popen(cmd, stdout=logfile, stderr=subprocess.STDOUT, start_new_session=True)
        logfile.close()
        self.current = "signin"
        self._signing_in = True
        self._keyboard(True)
        self.changed.emit("signin", "chromium", SIGNIN_URL)
        threading.Thread(target=self._watch, args=(self.proc,), daemon=True).start()
        return "Sign in to Google, then press knob 1 when you're done."

    def close(self):
        p = self.proc
        if p and p.poll() is None:
            try:
                os.killpg(p.pid, signal.SIGTERM)
                p.wait(timeout=4)
            except Exception:
                try:
                    os.killpg(p.pid, signal.SIGKILL)
                except Exception:
                    pass
        was_open = bool(self.current)
        self.proc = None
        self._keyboard(False)
        self._finish_signin()
        if self.current:
            self.current = ""
            self.changed.emit("", "", "")
        return "Okay." if was_open else ""

    def _watch(self, proc):
        proc.wait()
        if proc is self.proc:       # closed from inside the browser
            self.proc = None
            self._keyboard(False)
            self.current = ""
            self.changed.emit("", "", "")
            self._finish_signin()

    def _finish_signin(self):
        if self._signing_in:
            self._signing_in = False
            self.signin_done.emit(str(self.signin_profile))
