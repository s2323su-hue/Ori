#!/usr/bin/env bash
# Installs the voice recognition add-on (sherpa-onnx) into the Python the voice
# service runs with, then restarts it. Run once:  bash ~/ori-next/ori/tools/setup_voice_id.sh
set -e
PY=$(systemctl --user show ori-assistant -p ExecStart --value | grep -o 'path=[^ ;]*' | head -1 | cut -d= -f2)
[ -x "$PY" ] || PY="$HOME/ori-next/venv/bin/python"
echo "Voice service Python: $PY"
"$PY" -m pip install --upgrade sherpa-onnx
"$PY" -c "import sherpa_onnx; print('sherpa-onnx', sherpa_onnx.__version__, 'OK')"
systemctl --user restart ori-assistant
echo
echo "Done. Now say: \"Hey Jarvis, learn my voice\" and follow along (five short sentences)."
