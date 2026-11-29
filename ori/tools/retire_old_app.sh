#!/usr/bin/env bash
# Retire the old AIClock app safely.
#
#   1. stops and removes the old aiclock / ori-voice services
#   2. copies the keys and voice files Ori 2 still needs into Ori 2's own folders
#   3. gives the voice assistant its own libraries (it was borrowing the old venv)
#   4. renames ~/AIClock to ~/AIClock.old  (nothing is deleted yet)
#
# When Ori 2 has been fine for a few days:   rm -rf ~/AIClock.old
set -euo pipefail

ORI="$(cd "$(dirname "$0")/../.." && pwd)"
OLD="$HOME/AIClock"
KEYS="$HOME/.config/ori/keys"
MODELS="$HOME/.local/share/ori/models"
UNITS="$HOME/.config/systemd/user"
say() { printf '\n\033[1m%s\033[0m\n' "$*"; }

if ! systemctl --user is-active --quiet ori-ui; then
  echo "Ori 2 isn't running. Start it first (ori-switch new) so you know it works."
  exit 1
fi
if [ ! -d "$OLD" ]; then
  echo "No ~/AIClock folder found; nothing to retire."
  exit 0
fi

say "1/5  Stopping the old services"
for unit in aiclock.service ori-voice.service; do
  systemctl --user disable --now "$unit" 2>/dev/null || true
  if [ -f "$UNITS/$unit" ]; then
    mkdir -p "$HOME/.config/ori/old-units"
    mv "$UNITS/$unit" "$HOME/.config/ori/old-units/"
    echo "  removed $unit"
  fi
done
systemctl --user daemon-reload

say "2/5  Copying keys and voice files"
mkdir -p "$KEYS" "$MODELS"
chmod 700 "$KEYS"
copy() { if [ -e "$1" ]; then cp -a "$1" "$2"; echo "  $(basename "$1") -> $2"; fi; }
copy "$OLD/.env"                "$KEYS/spotify.env"
copy "$OLD/.spotify_cache"      "$KEYS/spotify_cache"
copy "$OLD/token.json"          "$KEYS/google_token.json"
copy "$OLD/credentials.json"    "$KEYS/google_credentials.json"
copy "$OLD/tuya/.env"           "$KEYS/tuya.env"
copy "$OLD/tuya/devices.json"   "$KEYS/tuya_devices.json"
copy "$OLD/config/ori_notion.json" "$KEYS/notion.json"
chmod 600 "$KEYS"/* 2>/dev/null || true
copy "$OLD/hey_ori.onnx"        "$MODELS/hey_ori.onnx"
[ -d "$OLD/voices" ] && cp -a "$OLD/voices" "$MODELS/" && echo "  voices/ -> $MODELS"

# Echo cancellation start-up script (lets Ori hear you over music).
AEC=""
for f in "$OLD"/ori-aec-start.sh "$OLD"/*/ori-aec-start.sh; do
  [ -f "$f" ] && AEC="$f" && break
done
if [ -n "$AEC" ]; then
  cp -a "$AEC" "$HOME/.local/share/ori/ori-aec-start.sh"
  chmod +x "$HOME/.local/share/ori/ori-aec-start.sh"
  echo "  ori-aec-start.sh -> ~/.local/share/ori"
  if grep -q "AIClock" "$HOME/.local/share/ori/ori-aec-start.sh"; then
    echo "  note: the echo-cancel script mentions ~/AIClock; check it still works after this."
  fi
fi

say "3/5  Voice libraries"
VOICE_PY="$ORI/venv/bin/python"
if ! "$VOICE_PY" -c "import faster_whisper, openwakeword, piper" 2>/dev/null; then
  echo "  installing into Ori 2's own environment (this can take a while)…"
  "$ORI/venv/bin/pip" install -r "$ORI/requirements-voice.txt"
fi
AEC_LINE=""
[ -x "$HOME/.local/share/ori/ori-aec-start.sh" ] && AEC_LINE="ExecStartPre=-$HOME/.local/share/ori/ori-aec-start.sh"
sed -i "s|^ExecStart=.*|ExecStart=$VOICE_PY -m ori.voice.service|" "$UNITS/ori-assistant.service"
sed -i "/^ExecStartPre=/d" "$UNITS/ori-assistant.service"
[ -n "$AEC_LINE" ] && sed -i "s|^ExecStart=|$AEC_LINE\nExecStart=|" "$UNITS/ori-assistant.service"
systemctl --user daemon-reload

say "4/5  Anything else still using ~/AIClock?"
others="$(grep -rlsI "AIClock" "$UNITS" "$HOME/.config/autostart" "$HOME/.config/labwc" "$HOME/.config/wayfire.ini" \
          /etc/systemd/system 2>/dev/null | grep -v -e ori-ui -e ori-assistant || true)"
if [ -n "$others" ]; then
  echo "These still point at ~/AIClock (send this list to Claude):"
  echo "$others" | sed 's/^/  /'
  echo
  echo "Leaving ~/AIClock in place so they keep working. Everything else is done."
  systemctl --user restart ori-ui ori-assistant
  exit 0
else
  echo "  nothing else found"
fi

say "5/5  Putting the old folder aside"
mv "$OLD" "$HOME/AIClock.old"
echo "  ~/AIClock -> ~/AIClock.old"
systemctl --user restart ori-ui ori-assistant
sleep 3
systemctl --user is-active --quiet ori-ui && echo "  Ori 2 display: running" || echo "  Ori 2 display: NOT running, check ori-logs"
systemctl --user is-active --quiet ori-assistant && echo "  Ori 2 voice:   running" || echo "  Ori 2 voice:   NOT running, check ori-logs"

cat <<EOF

Done. The old app no longer starts, and Ori 2 uses its own copies of everything.
If anything is missing, undo with:   mv ~/AIClock.old ~/AIClock
Once you're happy (give it a few days):   rm -rf ~/AIClock.old
EOF
