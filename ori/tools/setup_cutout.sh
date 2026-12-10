#!/usr/bin/env bash
# AI cutout for the Wardrobe's phone page: installs rembg (with onnxruntime) into Ori's
# display app, downloads the background-removal model, times a test cutout, and restarts Ori.
#
#   bash ~/ori-next/ori/tools/setup_cutout.sh            # the default model, isnet-general-use (~170 MB)
#   bash ~/ori-next/ori/tools/setup_cutout.sh u2netp     # a much smaller, faster, rougher model (~5 MB)
#
# If you pick another model, also set it in ~/.config/ori/ori.toml:
#   [wardrobe]
#   cutout_model = "u2netp"
set -euo pipefail
ORI="${ORI:-$HOME/ori-next}"
PY="$ORI/venv/bin/python"
MODEL="${1:-isnet-general-use}"

if [ ! -x "$PY" ]; then
  echo "Can't find Ori's Python at $PY. Run install.sh first." >&2
  exit 1
fi

echo "1/3  Installing the AI cutout libraries (a few minutes on the Pi)…"
"$ORI/venv/bin/pip" install --upgrade rembg onnxruntime

echo "2/3  Downloading the model ($MODEL) and trying it…"
"$PY" - "$MODEL" <<'PYEOF'
import io, sys, time
from PIL import Image, ImageDraw
from rembg import new_session, remove

t = time.time()
session = new_session(sys.argv[1])
print(f"     model ready in {time.time() - t:.1f} s")
img = Image.new("RGB", (480, 480), (236, 234, 230))
ImageDraw.Draw(img).rounded_rectangle((150, 60, 330, 430), 30, fill=(60, 85, 130))   # a pair of "jeans"
buf = io.BytesIO()
img.save(buf, "JPEG")
t = time.time()
mask = Image.open(io.BytesIO(remove(buf.getvalue(), session=session, only_mask=True, post_process_mask=True))).convert("L")
inside, outside = mask.getpixel((240, 240)), mask.getpixel((20, 20))
print(f"     a test cutout took {time.time() - t:.1f} s (inside {inside}, outside {outside}: {'OK' if inside > 128 > outside else 'check this'})")
PYEOF

echo "3/3  Restarting Ori…"
systemctl --user restart ori-ui
echo "Done. Open the wardrobe page on your phone: it should say \"AI cutout on\"."
