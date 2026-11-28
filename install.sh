#!/usr/bin/env bash
# Installs Ori 2 next to the old AIClock app. Nothing old is deleted or changed.
#   bash install.sh            install / update
#   ori-switch new | old       choose which version runs
set -euo pipefail

ORI="$(cd "$(dirname "$0")" && pwd)"
OLD="$HOME/AIClock"
UNITS="$HOME/.config/systemd/user"
BIN="$HOME/.local/bin"
say() { printf '\n\033[1m%s\033[0m\n' "$*"; }

say "1/5  Python environment"
if [ ! -d "$ORI/venv" ]; then
  python3 -m venv --system-site-packages "$ORI/venv"
fi
"$ORI/venv/bin/pip" install --upgrade pip >/dev/null
"$ORI/venv/bin/pip" install -r "$ORI/requirements.txt"

say "2/5  Voice environment"
VOICE_PY="$ORI/venv/bin/python"
if [ -x "$OLD/venv/bin/python" ] && "$OLD/venv/bin/python" -c "import faster_whisper, openwakeword, numpy" 2>/dev/null; then
  VOICE_PY="$OLD/venv/bin/python"
  echo "Reusing the voice libraries already installed in $OLD/venv"
  "$VOICE_PY" -c "import piper" 2>/dev/null || "$OLD/venv/bin/pip" install piper-tts || true
else
  "$ORI/venv/bin/pip" install -r "$ORI/requirements-voice.txt" || echo "Voice libraries failed to install; the display still works."
fi

say "3/5  Fonts (Nunito, Inter, Instrument Serif)"
FONTS="$ORI/ori/qml/fonts"
mkdir -p "$FONTS"
get() { [ -s "$FONTS/$1" ] || curl -fsSL -o "$FONTS/$1" "$2" || echo "  couldn't download $1 (Ori falls back to system fonts)"; }
get Nunito-Black.ttf        "https://cdn.jsdelivr.net/fontsource/fonts/nunito@latest/latin-900-normal.ttf"
get Nunito-Variable.ttf     "https://github.com/google/fonts/raw/main/ofl/nunito/Nunito%5Bwght%5D.ttf"
get Inter-Variable.ttf      "https://github.com/google/fonts/raw/main/ofl/inter/Inter%5Bopsz%2Cwght%5D.ttf"
get InstrumentSerif-Italic.ttf  "https://github.com/google/fonts/raw/main/ofl/instrumentserif/InstrumentSerif-Italic.ttf"
get InstrumentSerif-Regular.ttf "https://github.com/google/fonts/raw/main/ofl/instrumentserif/InstrumentSerif-Regular.ttf"

say "4/5  Services"
mkdir -p "$UNITS" "$BIN" "$HOME/.config/ori"
[ -f "$HOME/.config/ori/ori.toml" ] || cp "$ORI/ori.toml.example" "$HOME/.config/ori/ori.toml"

# Reuse the display settings that already work for the old app.
DISPLAY_ENV="Environment=QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=wayland-0"
if systemctl --user cat aiclock.service >/dev/null 2>&1; then
  found="$(systemctl --user cat aiclock.service | grep -E '^Environment=' | grep -E 'WAYLAND|QT_QPA|DISPLAY' | sed 's/ AICLOCK_[A-Z_]*=[^ ]*//g' || true)"
  [ -n "$found" ] && DISPLAY_ENV="$found"
fi

AEC_PRE=""
[ -x "$OLD/ori-aec-start.sh" ] && AEC_PRE="ExecStartPre=-$OLD/ori-aec-start.sh"

cat > "$UNITS/ori-ui.service" <<EOF
[Unit]
Description=Ori display
After=graphical-session.target pipewire.service
Conflicts=aiclock.service

[Service]
WorkingDirectory=$ORI
$DISPLAY_ENV
Environment=PYTHONUNBUFFERED=1
ExecStart=$ORI/venv/bin/python -m ori.main
Restart=on-failure
RestartSec=3

[Install]
WantedBy=default.target
EOF

cat > "$UNITS/ori-assistant.service" <<EOF
[Unit]
Description=Ori voice assistant
After=ori-ui.service pipewire.service pipewire-pulse.service
Conflicts=ori-voice.service

[Service]
WorkingDirectory=$ORI
Environment=PYTHONUNBUFFERED=1 PYTHONPATH=$ORI
$AEC_PRE
ExecStart=$VOICE_PY -m ori.voice.service
Restart=on-failure
RestartSec=5

[Install]
WantedBy=default.target
EOF

cat > "$BIN/ori-switch" <<'EOF'
#!/usr/bin/env bash
# ori-switch new  -> run Ori 2      ori-switch old -> back to AIClock
case "$1" in
  new) systemctl --user disable --now aiclock.service ori-voice.service 2>/dev/null
       systemctl --user enable --now ori-ui.service ori-assistant.service
       echo "Ori 2 is running.";;
  old) systemctl --user disable --now ori-ui.service ori-assistant.service 2>/dev/null
       systemctl --user enable --now aiclock.service ori-voice.service
       echo "Old AIClock is running.";;
  *)   echo "usage: ori-switch new|old"; exit 1;;
esac
EOF
cat > "$BIN/ori-google-signin" <<EOF
#!/usr/bin/env bash
cd "$ORI" && exec "$ORI/venv/bin/python" -m ori.tools.google_signin
EOF
cat > "$BIN/ori-spotify-signin" <<EOF
#!/usr/bin/env bash
cd "$ORI" && exec "$ORI/venv/bin/python" -m ori.tools.spotify_signin
EOF
cat > "$BIN/ori-logs" <<'EOF'
#!/usr/bin/env bash
journalctl --user -u ori-ui -u ori-assistant -f -n 50
EOF
chmod +x "$BIN"/ori-switch "$BIN"/ori-google-signin "$BIN"/ori-spotify-signin "$BIN"/ori-logs
systemctl --user daemon-reload

say "5/5  Quick check"
"$ORI/venv/bin/python" -c "import PySide6, spotipy, serial; print('display libraries OK, Qt', PySide6.__version__)"
"$VOICE_PY" -c "import faster_whisper, openwakeword; print('voice libraries OK')" 2>/dev/null || echo "voice libraries missing (display still works)"

cat <<EOF

Installed. Your old AIClock app is untouched.

  Try it now:          ori-switch new
  Go back any time:    ori-switch old
  Watch the logs:      ori-logs
  Calendar sign-in:    ori-google-signin
  Settings:            ~/.config/ori/ori.toml
EOF
