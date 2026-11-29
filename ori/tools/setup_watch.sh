#!/usr/bin/env bash
# Installs what the Watch page needs: Chromium and Widevine (for Netflix and Disney+).
set -e
sudo apt update
sudo apt install -y chromium || sudo apt install -y chromium-browser
sudo apt install -y libwidevinecdm0
sudo apt install -y wtype || true
sudo apt install -y squeekboard || true   # on-screen keyboard for Chromium (sign-in, Netflix)     # lets ori-type type into the sign-in browser
echo
echo "Done. Restart Ori:  systemctl --user restart ori-ui"
echo "Then on the Watch page, open each app once and sign in; Ori remembers it."
