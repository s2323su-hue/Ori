"""Wardrobe: your closet, an outfit board, saved looks and an AI stylist.

Ported from the wardrobe web prototype (wardrobe-ref/ in the project): the same item model,
outfit scoring, slot cycling and starter pieces. Everything lives on the Pi in
~/.local/share/ori/wardrobe/ (wardrobe.json plus the photos in photos/).

Clothes are added from a phone at http://<clock>.local:8790/wardrobe (share.py), where the
background is cut out in the phone's browser and the AI names and sorts each piece.
The AI is Ori's own (ChatGPT through the voice service, or the Hailo fallback).
"""
import base64
import colorsys
import json
import logging
import random
import re
import threading
import time

from ..core.config import DATA_DIR

log = logging.getLogger("wardrobe")
WDIR = DATA_DIR / "wardrobe"
PHOTOS = WDIR / "photos"
DATA = WDIR / "wardrobe.json"
CATS = ("top", "bottom", "shoes", "acc")
LABEL = {"top": "Tops", "bottom": "Bottoms", "shoes": "Shoes", "acc": "Accessories"}
MAX_ITEMS = 500


# ---------- colour and outfit scoring (as in the prototype) ----------
def hsl(hexc):
    m = re.fullmatch(r"#?([0-9a-fA-F]{6})", hexc or "")
    if not m:
        return 0.0, 0.0, 0.5
    n = int(m.group(1), 16)
    r, g, b = (n >> 16 & 255) / 255, (n >> 8 & 255) / 255, (n & 255) / 255
    h, l, s = colorsys.rgb_to_hls(r, g, b)
    return h * 360, s, l


def is_neutral(c):
    h, s, l = c
    return (s < .2 or l < .16 or l > .9 or (195 < h < 255 and s < .6 and l < .6)
            or (15 <= h <= 60 and s < .55 and .25 < l < .85))


def pair_score(a, b):
    A, B = hsl(a.get("color")), hsl(b.get("color"))
    if is_neutral(A) or is_neutral(B):
        return 1.0
    d = abs(A[0] - B[0])
    dh = min(d, 360 - d)
    return .9 if dh < 35 else .8 if dh > 150 else .4 if dh < 90 else .5


def score_outfit(items):
    if len(items) < 2:
        return 0.0
    pairs = [(a, b) for i, a in enumerate(items) for b in items[i + 1:]]
    s = sum(pair_score(a, b) for a, b in pairs) / len(pairs)
    fs = [i.get("f") or 3 for i in items]
    s -= .15 * max(0, max(fs) - min(fs) - 1)
    if len({i.get("season") for i in items if i.get("season") not in (None, "all")}) > 1:
        s -= .2
    if sum(1 for i in items if not is_neutral(hsl(i.get("color")))) > 2:
        s -= .25
    return s


def default_scale(name, cat):
    """How big a piece is next to a typical one of its type (1 = jeans, a tee, sneakers)."""
    n = (name or "").lower()
    rules = {"bottom": [(r"\bmini\b", .6), (r"short", .62), (r"\bskort|\bmini skirt", .6), (r"skirt", .78),
                        (r"crop|capri|culotte|3/4", .82), (r"maxi|wide[- ]leg|flare", 1.05)],
             "top": [(r"crop", .78), (r"\btank|cami|vest\b", .85), (r"coat|parka|trench|overcoat|longline|dress", 1.18),
                     (r"jacket|hoodie|sweater|jumper|cardigan|blazer", 1.05)],
             "shoes": [(r"sandal|slide|flip|slipper", .85), (r"knee|thigh", 1.2), (r"boot", 1.05)],
             "acc": [(r"chain|necklace|bracelet|ring|watch|earring", .75), (r"backpack|tote", 1.1)]}
    for pat, sc in rules.get(cat, []):
        if re.search(pat, n):
            return sc
    return 1.0


def is_hat(item):
    return bool(item) and item.get("cat") == "acc" and re.search(r"\b(cap|hat|beanie|beret|bucket)\b", item.get("name", ""), re.I)


# ---------- the starter pieces, drawn as SVG (as in the prototype) ----------
def _shade(h, a, lighten=False):
    n = int(h[1:], 16)
    out = []
    for v in (n >> 16 & 255, n >> 8 & 255, n & 255):
        v = v + (255 - v) * a if lighten else v * (1 - a)
        out.append(f"{max(0, min(255, round(v))):02x}")
    return "#" + "".join(out)


def garment_svg(kind, c):
    d, l = _shade(c, .25), _shade(c, .28, True)
    st = f'stroke="{d}" stroke-width="2.5" stroke-linejoin="round" stroke-linecap="round"'
    if kind == "tee":
        g = (f'<path d="M62 28 L86 20 Q100 38 114 20 L138 28 L182 62 L162 92 L142 78 L142 180 L58 180 L58 78 L38 92 L18 62 Z" fill="{c}" {st}/>'
             f'<path d="M86 20 Q100 38 114 20" fill="none" stroke="{d}" stroke-width="5" stroke-linecap="round"/>'
             f'<path d="M58 78 L62 34 M142 78 L138 34 M60 172 H140" stroke="{d}" stroke-width="1.5" opacity=".45" fill="none"/>')
    elif kind == "hoodie":
        g = (f'<path d="M62 34 L86 24 Q100 44 114 24 L138 34 L184 74 L174 156 L150 154 L142 96 L142 182 L58 182 L58 96 L50 154 L26 156 L16 74 Z" fill="{c}" {st}/>'
             f'<path d="M78 26 Q100 2 122 26 Q114 54 100 58 Q86 54 78 26 Z" fill="{_shade(c, .14)}" {st}/>'
             f'<path d="M94 58 V90 M106 58 V90" stroke="{l}" stroke-width="2.5" stroke-linecap="round"/>'
             f'<path d="M68 132 H132 L140 168 H60 Z" fill="none" {st}/>'
             f'<path d="M26 156 L50 154 M150 154 L174 156 M60 176 H140" stroke="{d}" stroke-width="6" opacity=".5" fill="none"/>')
    elif kind == "shirt":
        dots = "".join(f'<circle cx="100" cy="{y}" r="2.6" fill="{d}"/>' for y in (66, 92, 118, 144, 170))
        g = (f'<path d="M60 30 L88 22 L100 40 L112 22 L140 30 L184 74 L176 158 L152 156 L142 98 L142 184 L58 184 L58 98 L48 156 L24 158 L16 74 Z" fill="{c}" {st}/>'
             f'<path d="M88 22 L100 40 L80 52 L66 34 Z M112 22 L100 40 L120 52 L134 34 Z" fill="{l}" {st}/>'
             f'<path d="M100 40 V184" stroke="{d}" stroke-width="2" fill="none"/>'
             f'<path d="M112 78 H132 V98 H112 Z" fill="none" stroke="{d}" stroke-width="1.8"/>{dots}')
    elif kind == "sweater":
        knit = "".join(f'<path d="M{x} 50 V164" stroke="{d}" stroke-width="1.5" opacity=".25" fill="none"/>' for x in range(70, 131, 12))
        g = (f'<path d="M62 30 L88 22 Q100 36 112 22 L138 30 L184 74 L176 160 L150 158 L142 98 L142 182 L58 182 L58 98 L50 158 L24 160 L16 74 Z" fill="{c}" {st}/>{knit}'
             f'<path d="M88 22 Q100 36 112 22" fill="none" stroke="{d}" stroke-width="7" stroke-linecap="round"/>'
             f'<path d="M24 160 L50 158 M150 158 L176 160 M60 175 H140" stroke="{d}" stroke-width="9" opacity=".4" fill="none"/>')
    elif kind == "jeans":
        g = (f'<path d="M62 18 H138 L150 186 H108 L100 76 L92 76 L92 186 H50 Z" fill="{c}" {st}/>'
             f'<path d="M62 18 H138 V32 H62 Z" fill="{d}" opacity=".35"/>'
             f'<path d="M100 32 V76 M66 32 Q84 50 90 32 M134 32 Q116 50 110 32" fill="none" stroke="{d}" stroke-width="2"/>'
             f'<path d="M68 92 L60 182 M132 92 L140 182" stroke="{l}" stroke-width="2" stroke-dasharray="4 4" fill="none"/>')
    elif kind == "trousers":
        g = (f'<path d="M64 18 H136 L144 186 H108 L100 80 L92 80 L92 186 H56 Z" fill="{c}" {st}/>'
             f'<path d="M64 18 H136 V30 H64 Z" fill="{d}" opacity=".35"/><circle cx="100" cy="24" r="3" fill="{l}"/>'
             f'<path d="M100 30 V80 M74 96 L72 182 M126 96 L128 182" stroke="{l}" stroke-width="1.8" opacity=".7" fill="none"/>')
    elif kind == "shorts":
        g = (f'<path d="M60 22 H140 L154 128 H108 L100 72 L92 72 L92 128 H46 Z" fill="{c}" {st}/>'
             f'<path d="M60 22 H140 V36 H60 Z" fill="{d}" opacity=".35"/>'
             f'<path d="M100 36 V72 M66 38 Q82 54 88 38 M134 38 Q118 54 112 38 M50 120 H92 M108 120 H150" fill="none" stroke="{d}" stroke-width="2"/>')
    elif kind == "skirt":
        g = (f'<path d="M68 28 H132 L176 168 Q100 182 24 168 Z" fill="{c}" {st}/>'
             f'<path d="M68 28 H132 V42 H68 Z" fill="{d}" opacity=".35"/>'
             f'<path d="M84 44 L62 172 M100 44 V178 M116 44 L138 172" stroke="{d}" stroke-width="1.8" opacity=".5" fill="none"/>')
    elif kind == "sneakers":
        g = (f'<path d="M16 150 H186 Q190 150 190 158 Q190 170 176 170 H30 Q16 170 16 158 Z" fill="#f4f1ea" {st}/>'
             f'<path d="M20 152 Q18 120 42 116 L66 108 Q82 92 104 100 L124 114 Q176 120 188 150 Z" fill="{c}" {st}/>'
             f'<path d="M152 124 Q178 130 186 148 L158 148 Z" fill="{l}" opacity=".6"/>'
             f'<path d="M82 104 L96 118 M94 98 L108 112 M106 98 L120 110" stroke="{_shade(c, .75, True)}" stroke-width="3" stroke-linecap="round" fill="none"/>'
             f'<path d="M22 136 Q20 122 32 118" fill="none" stroke="{d}" stroke-width="2"/>')
    elif kind == "boots":
        laces = "".join(f'<path d="M50 {y} L96 {y}" stroke="{l}" stroke-width="3" stroke-linecap="round"/>' for y in (50, 64, 78, 92))
        g = (f'<path d="M46 20 H98 L100 104 Q140 112 168 126 Q190 134 190 154 L190 162 H40 Q34 100 46 20 Z" fill="{c}" {st}/>'
             f'<path d="M36 158 H192 V172 Q192 176 186 176 H44 Q36 176 36 168 Z" fill="{_shade(c, .55)}" {st}/>'
             f'<path d="M46 20 H98 V34 H46 Z" fill="{l}" opacity=".4"/>{laces}')
    elif kind == "loafers":
        g = (f'<path d="M22 140 Q24 118 52 114 L100 112 Q150 116 178 138 Q192 148 188 160 H22 Z" fill="{c}" {st}/>'
             f'<path d="M20 156 H190 V168 Q190 172 184 172 H28 Q20 172 20 164 Z" fill="{_shade(c, .5)}" {st}/>'
             f'<path d="M52 114 Q70 126 100 112" fill="{_shade(c, .5)}" stroke="none"/>'
             f'<path d="M92 118 H122 V130 H92 Z" fill="none" stroke="{d}" stroke-width="2.2"/>'
             f'<path d="M104 118 V130" stroke="{d}" stroke-width="1.5"/>')
    elif kind == "cap":
        g = (f'<path d="M34 124 Q30 52 100 48 Q168 52 164 124 Z" fill="{c}" {st}/>'
             f'<path d="M110 118 Q176 106 196 128 Q150 142 110 132 Z" fill="{_shade(c, .15)}" {st}/>'
             f'<path d="M100 48 Q82 84 84 124 M100 48 Q118 84 116 124" stroke="{d}" stroke-width="1.8" opacity=".5" fill="none"/>'
             f'<circle cx="100" cy="48" r="4" fill="{d}"/>')
    elif kind == "beanie":
        ribs = "".join(f'<path d="M{x} 120 V142" stroke="{d}" stroke-width="1.5" opacity=".5" fill="none"/>' for x in range(44, 157, 10))
        g = (f'<path d="M40 128 Q36 40 100 36 Q164 40 160 128 Z" fill="{c}" {st}/>'
             f'<path d="M34 116 H166 V146 H34 Z" fill="{l}" {st}/>{ribs}')
    elif kind == "belt":
        holes = "".join(f'<circle cx="{x}" cy="99" r="3" fill="{d}"/>' for x in (120, 134, 148, 162, 176))
        g = (f'<rect x="8" y="84" width="184" height="30" rx="6" fill="{c}" {st}/>{holes}'
             f'<rect x="20" y="78" width="30" height="42" rx="4" fill="none" stroke="#b9b9b9" stroke-width="5"/>'
             f'<path d="M35 99 H72" stroke="#b9b9b9" stroke-width="4" stroke-linecap="round"/>'
             f'<path d="M80 90 H186 M80 108 H186" stroke="{l}" stroke-width="1.5" stroke-dasharray="4 4" fill="none"/>')
    elif kind == "chain":
        g = (f'<path d="M26 36 Q100 196 174 36" fill="none" stroke="{d}" stroke-width="9" stroke-linecap="round" stroke-dasharray="11 5"/>'
             f'<path d="M26 36 Q100 196 174 36" fill="none" stroke="{c}" stroke-width="6" stroke-linecap="round" stroke-dasharray="11 5"/>'
             f'<circle cx="100" cy="120" r="9" fill="{c}" {st}/>')
    else:   # tote
        g = (f'<path d="M66 78 Q66 18 100 18 Q134 18 134 78" fill="none" stroke="{d}" stroke-width="9" stroke-linecap="round"/>'
             f'<path d="M36 74 H164 L174 186 H26 Z" fill="{c}" {st}/>'
             f'<rect x="64" y="108" width="72" height="44" rx="4" fill="none" stroke="{d}" stroke-width="2"/>')
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="400" height="400" viewBox="0 0 200 200">{g}</svg>'


STARTER = [
    ("White tee", "top", "tee", "#f1efe9", 2, "warm", ["basic", "casual"]), ("Black tee", "top", "tee", "#26262a", 2, "warm", ["basic"]),
    ("Black hoodie", "top", "hoodie", "#2f2f33", 1, "cool", ["streetwear", "cozy"]), ("Grey sweater", "top", "sweater", "#8a8d93", 3, "cool", ["knit", "smart casual"]),
    ("Light blue shirt", "top", "shirt", "#a9c4e4", 4, "all", ["button-up", "smart"]), ("Mustard sweater", "top", "sweater", "#d9a21b", 2, "cool", ["knit", "bold"]),
    ("Blue jeans", "bottom", "jeans", "#4a6a94", 2, "all", ["denim", "casual"]), ("Black jeans", "bottom", "jeans", "#26262a", 2, "all", ["denim"]),
    ("Beige trousers", "bottom", "trousers", "#cdbb97", 3, "all", ["chino", "smart casual"]), ("Black trousers", "bottom", "trousers", "#2b2b30", 4, "all", ["tailored", "smart"]),
    ("Beige shorts", "bottom", "shorts", "#d8c7a3", 2, "warm", ["summer"]), ("Navy skirt", "bottom", "skirt", "#27406f", 3, "all", ["pleated"]),
    ("White sneakers", "shoes", "sneakers", "#f1efe9", 2, "all", ["clean", "casual"]), ("Black sneakers", "shoes", "sneakers", "#2b2b30", 2, "all", ["streetwear"]),
    ("Brown loafers", "shoes", "loafers", "#6b4a35", 4, "all", ["smart"]), ("Black boots", "shoes", "boots", "#222226", 3, "cool", ["rugged"]),
    ("Black cap", "acc", "cap", "#26262a", 2, "warm", ["casual"]), ("Grey beanie", "acc", "beanie", "#6f737a", 2, "cool", ["winter"]),
    ("Tan belt", "acc", "belt", "#a67c52", 3, "all", ["leather"]), ("Silver chain", "acc", "chain", "#c0c4c9", 2, "all", ["jewelry"]),
    ("Canvas tote", "acc", "tote", "#cdbb97", 2, "all", ["bag"]),
]


def slug(name):
    return "st-" + re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")


# ---------- the AI stylist and photo scan ----------
SCAN_PROMPT = ('Look at this photo of one clothing item. Reply with ONLY JSON like {"name":"short descriptive name, max 5 words, '
               'e.g. navy oversized hoodie","category":"top|bottom|shoes|acc","formality":3,"season":"warm|cool|all",'
               '"tags":["up to 4 style words"],"size":1.0}. formality: 1 loungewear, 2 casual, 3 smart casual, 4 business, 5 formal. '
               'size: how big it is next to a typical piece of its category (full-length jeans, a regular tee, sneakers): '
               'e.g. shorts 0.6, mini skirt 0.6, cropped top 0.8, long coat 1.2.')


def first_json(text):
    """The first {...} object in a reply, or {}."""
    if not text:
        return {}
    try:
        return json.loads(text[text.index("{"):text.rindex("}") + 1])
    except (ValueError, json.JSONDecodeError):
        return {}


def stylist_messages(items, vibe, weather=""):
    closet = [{"id": i["id"], "name": i["name"], "category": i["cat"], "color": i.get("color"),
               "formality": i.get("f"), "season": i.get("season"), "tags": i.get("tags", [])} for i in items]
    ask = ("You are a friendly fashion stylist. Using ONLY items from this closet (JSON): " + json.dumps(closet)
           + f'\nThe person wants this vibe: "{vibe[:200]}"'
           + (f"\nToday's weather in Singapore: {weather}. Dress for it." if weather else "")
           + "\nPick THREE different outfits that fit the vibe, each a different take on it (for example classic, "
             "relaxed, bolder). Each: at most one item per category (top, bottom, shoes, acc); accessories are optional; "
             "the colours, formality and season must go together. "
             'Reply with ONLY JSON like {"looks":[{"name":"2-3 word title","ids":["id1","id2"],'
             '"reason":"one short, friendly sentence on why it works"}]}.')
    return [{"role": "system", "content": "You reply with JSON only."}, {"role": "user", "content": ask}]


def parse_looks(text):
    """The stylist's reply as a list of {name, ids, reason} (also takes the older single-look reply)."""
    j = first_json(text)
    looks = j.get("looks") if isinstance(j.get("looks"), list) else ([j] if j.get("ids") else [])
    out = []
    for lk in looks[:4]:
        if isinstance(lk, dict) and isinstance(lk.get("ids"), list) and lk["ids"]:
            out.append({"name": str(lk.get("name") or "")[:40], "ids": [str(i) for i in lk["ids"]][:4],
                        "reason": str(lk.get("reason") or "")[:300]})
    return out


CHECK_PROMPT = (
    "You are an honest, friendly fashion stylist. Look at this outfit{photos} and judge whether the pieces go together: "
    "colours, formality, season, proportions and style. The pieces:\n{pieces}\n{weather}"
    "Other pieces in the closet you could swap in (id: name):\n{closet}\n"
    'Reply with ONLY JSON like {{"score": 1-10, "verdict": "2-4 word headline", '
    '"notes": "one or two short sentences: what works, and what doesn\'t", '
    '"swap": {{"id": "a closet id that would improve it, or empty if it already works", "why": "short reason"}}}}.'
)


def _clamp_scale(v, default=1.0):
    try:
        return round(max(0.4, min(1.6, float(v))), 2)
    except (TypeError, ValueError):
        return default


class AICutout:
    """Background removal with a trained model (rembg) on the Pi, for the phone page.
    Set up once with ori/tools/setup_cutout.sh; without it the phone page uses its own
    colour-based cutout. The model loads once (in the background) and stays ready."""

    def __init__(self, cfg=None):
        import importlib.util
        cfg = cfg or {}
        self.model = str(cfg.get("cutout_model", "isnet-general-use"))
        self.enabled = str(cfg.get("cutout", "auto")) != "colour"
        self.available = self.enabled and importlib.util.find_spec("rembg") is not None
        self._session = None
        self._lock = threading.Lock()
        self._warming = False

    def warm(self):
        """Load the model in the background (called when the phone page opens)."""
        if not self.available or self._session is not None or self._warming:
            return
        self._warming = True

        def run():
            try:
                with self._lock:
                    self._load()
            except Exception as exc:
                log.warning("AI cutout unavailable: %s", exc)
                self.available = False
            finally:
                self._warming = False
        threading.Thread(target=run, name="cutout-load", daemon=True).start()

    def _load(self):
        if self._session is None:
            from rembg import new_session
            t = time.time()
            self._session = new_session(self.model)
            log.info("AI cutout ready (%s, %.1f s)", self.model, time.time() - t)

    def mask(self, image_bytes):
        """A photo (JPEG/PNG bytes) -> its mask as a greyscale PNG (white = the piece), or None."""
        if not self.available:
            return None
        from rembg import remove
        with self._lock:
            self._load()
            t = time.time()
            out = remove(image_bytes, session=self._session, only_mask=True, post_process_mask=True)
            log.info("AI cutout: %.1f s", time.time() - t)
        return out if isinstance(out, (bytes, bytearray)) else None


class Wardrobe:
    def __init__(self, bridge, ai=None, weather=None, cutter=None):
        """ai(messages, vision=False) -> text or None (blocking; called off the UI thread).
        weather() -> a short description of today's weather, or ""."""
        self.bridge, self.ai, self.weather = bridge, ai, weather or (lambda: "")
        self.cutter = cutter
        PHOTOS.mkdir(parents=True, exist_ok=True)
        self._lock = threading.RLock()
        try:
            d = json.loads(DATA.read_text())
        except (OSError, ValueError):
            d = {}
        self.items = [i for i in d.get("items", []) if isinstance(i, dict) and i.get("cat") in CATS]
        self.saved = [o for o in d.get("saved", []) if isinstance(o, dict)]
        self.outfit = {k: v for k, v in (d.get("outfit") or {}).items() if k in CATS}
        self.why = d.get("why", "")
        self.locks = {}
        self.busy = False
        self.status = ""
        self.looks, self.look_index = [], 0      # the stylist's three takes on a vibe
        self.check = {}                          # the AI's match check of the outfit on the board
        self.checking = False
        if not self.items and not d.get("seeded"):
            self.add_starter(quiet=True)
        self._seeded = True
        if not any(self.by_id(i) for i in self.outfit.values()):
            self.outfit = self.curate({})
            self.why = self.note(self.outfit)
        self._save()
        self.emit()

    # ---------- storage ----------
    def _save(self):
        with self._lock:
            WDIR.mkdir(parents=True, exist_ok=True)
            tmp = DATA.with_suffix(".tmp")
            tmp.write_text(json.dumps({"items": self.items, "saved": self.saved, "outfit": self.outfit,
                                       "why": self.why, "seeded": True}))
            tmp.replace(DATA)

    def by_id(self, id_):
        return next((i for i in self.items if i["id"] == id_), None)

    def view(self):
        def item(i):
            p = PHOTOS / i["photo"] if i.get("photo") else None
            sp = PHOTOS / i["side"] if i.get("side") else None
            return {"id": i["id"], "name": i["name"], "cat": i["cat"], "color": i.get("color", "#888888"),
                    "url": p.as_uri() if p and p.exists() else "", "cut": bool(i.get("cut")),
                    "sideUrl": sp.as_uri() if sp and sp.exists() else "", "sideCut": bool(i.get("side_cut")),
                    # the starter drawings already have their proportions drawn in
                    "scale": float(i.get("scale") or (1.0 if i.get("src") == "starter" else default_scale(i["name"], i["cat"]))),
                    "hat": bool(is_hat(i))}
        items = [item(i) for i in self.items]
        saved = []
        for n, o in enumerate(self.saved):
            pieces = [self.by_id(o.get(c)) for c in CATS]
            saved.append({"index": n, "names": " · ".join(p["name"] for p in pieces if p),
                          "pieces": [item(p) for p in pieces if p]})
        check = self.check if self.check.get("key") == self._key() else {}
        if check.get("swap_id") and not self.by_id(check["swap_id"]):
            check = dict(check, swap_id="", swap_name="")
        return {"items": items, "outfit": {c: self.outfit.get(c, "") for c in CATS},
                "why": self.why, "locks": {c: bool(self.locks.get(c)) for c in CATS},
                "saved": saved, "busy": self.busy, "status": self.status,
                "counts": {c: sum(1 for i in self.items if i["cat"] == c) for c in CATS},
                "match": self.match(),
                "looks": [{"name": lk["name"]} for lk in self.looks], "lookIndex": self.look_index,
                "check": check, "checking": self.checking}

    def _key(self):
        return "|".join(self.outfit.get(c, "") for c in CATS)

    def match(self):
        """The instant (no AI) match meter: the prototype's outfit score as 0-100 and a word."""
        its = self._pick_items(self.outfit)
        if len(its) < 2:
            return {"score": 0, "label": ""}
        sc = max(0, min(100, round(score_outfit(its) * 100)))
        return {"score": sc, "label": "Great match" if sc >= 85 else "Good match" if sc >= 65
                else "Could work" if sc >= 45 else "Clashing"}

    def emit(self):
        v = self.view()
        try:
            self.bridge.call_in_ui(lambda: self.bridge.set("wardrobe", v))
        except Exception as exc:
            log.info("couldn't update the screen: %s", exc)

    # ---------- outfits ----------
    def _pick_items(self, o):
        return [i for i in (self.by_id(o.get(c)) for c in CATS) if i]

    def curate(self, locked):
        cands = []
        for _ in range(14):
            o = {}
            for c in CATS:
                if locked.get(c) and self.by_id(locked[c]):
                    o[c] = locked[c]
                    continue
                pool = [i for i in self.items if i["cat"] == c]
                if pool and (c != "acc" or random.random() < .6):
                    o[c] = random.choice(pool)["id"]
            cands.append((score_outfit(self._pick_items(o)) + random.random() * .08, o))
        cands.sort(key=lambda c: c[0], reverse=True)
        return random.choice(cands[:3])[1] if cands else {}

    def note(self, o):
        its = self._pick_items(o)
        if len(its) < 2:
            return ""
        col = [i for i in its if not is_neutral(hsl(i.get("color")))]
        if not col:
            return "An all-neutral palette: easy to wear and hard to get wrong."
        if len(col) == 1:
            return f"Neutral base with one accent: {col[0]['name'].lower()}."
        return "Two colours that sit well together." if len(col) == 2 else "A bold, colourful look."

    def describe(self, o=None):
        its = self._pick_items(o or self.outfit)
        names = [i["name"].lower() for i in its]
        if not names:
            return "Your closet is empty."
        return (", ".join(names[:-1]) + " and " + names[-1]) if len(names) > 1 else names[0]

    def shuffle(self):
        with self._lock:
            locked = {c: self.outfit.get(c) for c in CATS if self.locks.get(c) and self.outfit.get(c)}
            self.outfit = self.curate(locked)
            self.why = self.note(self.outfit)
            self.status = ""
            self.looks = []
            self._save()
        self.emit()
        return f"How about {self.describe()}?"

    def cycle(self, cat, dir=1):
        if cat not in CATS:
            return ""
        with self._lock:
            pool = [i for i in self.items if i["cat"] == cat]
            if not pool:
                return ""
            opts = ([None] if cat == "acc" else []) + pool
            cur = self.outfit.get(cat)
            ids = [i["id"] if i else None for i in opts]
            k = ids.index(cur) if cur in ids else (-1 if dir > 0 else 0)
            nxt = opts[(k + int(dir)) % len(opts)]
            if nxt:
                self.outfit[cat] = nxt["id"]
            else:
                self.outfit.pop(cat, None)
            self.why = self.note(self.outfit)
            self._save()
        self.emit()
        return ""

    def put(self, id_):
        """Wear this piece (tapped in the closet): it replaces whatever is in its slot."""
        it = self.by_id(id_)
        if not it:
            return ""
        with self._lock:
            self.outfit[it["cat"]] = it["id"]
            self.why = self.note(self.outfit)
            self._save()
        self.emit()
        return ""

    def resize(self, id_, scale=None, by=None):
        """A piece's size on the board: set it, change it by a factor, or (no values) back to its default."""
        it = self.by_id(id_)
        if not it:
            return ""
        with self._lock:
            cur = float(it.get("scale") or (1.0 if it.get("src") == "starter" else default_scale(it["name"], it["cat"])))
            if scale is None and by is None:
                it.pop("scale", None)
            else:
                it["scale"] = _clamp_scale(scale if scale is not None else cur * float(by), cur)
            self._save()
        self.emit()
        return ""

    def lock(self, cat):
        if cat in CATS:
            self.locks[cat] = not self.locks.get(cat)
            self.emit()
        return ""

    def apply(self, ids, reason=""):
        with self._lock:
            o = {}
            for id_ in ids or []:
                i = self.by_id(str(id_))
                if i:
                    o[i["cat"]] = i["id"]
            if not o:
                return False
            self.outfit, self.locks = o, {}
            self.why = str(reason or self.note(o))[:300]
            self.status = ""
            self.looks = []
            self._save()
        self.emit()
        return True

    # ---------- the AI stylist ----------
    def style(self, vibe=""):
        """Touch: pick an outfit for a vibe in the background; the board updates when it's ready."""
        vibe = (vibe or "").strip() or "something good for today"
        if self.busy:
            return ""
        if len(self.items) < 3:
            return "Add a few more pieces first."
        if self.ai is None:
            return "The stylist isn't available."
        self.busy, self.status = True, f"Styling “{vibe}”…"
        self.emit()
        threading.Thread(target=self._style, args=(vibe,), name="stylist", daemon=True).start()
        return ""

    def _style(self, vibe):
        try:
            looks = parse_looks(self.ai(stylist_messages(self.items, vibe, self.weather())))
            ok = self.set_looks(looks)
            self.status = "" if ok else "The stylist couldn't answer. Try again in a moment."
        except Exception as exc:
            log.warning("stylist failed: %s", exc)
            self.status = "The stylist couldn't answer. Try again in a moment."
        finally:
            self.busy = False
            self.emit()

    def set_looks(self, looks):
        """The stylist's takes on a vibe: show the first; ‹ › (or "next look") flips through them."""
        looks = [lk for lk in looks if any(self.by_id(i) for i in lk["ids"])]
        if not looks:
            return False
        self.looks, self.look_index = looks, 0
        return self._show_look()

    def _show_look(self):
        lk = self.looks[self.look_index]
        reason = (lk["name"] + ": " if lk.get("name") else "") + (lk.get("reason") or "")
        looks, idx = self.looks, self.look_index
        ok = self.apply(lk["ids"], reason)
        self.looks, self.look_index = looks, idx          # apply() keeps them
        self.emit()
        return ok

    def look(self, dir=1):
        if not self.looks:
            return self.shuffle()
        self.look_index = (self.look_index + int(dir)) % len(self.looks)
        self._show_look()
        lk = self.looks[self.look_index]
        return lk.get("reason") or ""

    # ---------- the AI match check ----------
    def check_messages(self):
        """The question for the AI, with photos of the pieces that have real photos (not the drawings)."""
        its = self._pick_items(self.outfit)
        if len(its) < 2:
            return None, False
        pieces = "\n".join(f"- {i['id']}: {i['name']} ({LABEL[i['cat']].lower()}, colour {i.get('color')}, "
                           f"formality {i.get('f', 3)}/5, {i.get('season', 'all')} season)" for i in its)
        worn = {i["id"] for i in its}
        closet = "\n".join(f"{i['id']}: {i['name']}" for i in self.items if i["id"] not in worn)[:3000]
        images = []
        for i in its:
            for key in ("photo", "side"):
                p = PHOTOS / i[key] if i.get(key) else None
                if p and p.exists() and p.suffix.lower() in (".jpg", ".jpeg", ".png", ".webp") and p.stat().st_size < 3_000_000:
                    mime = {".png": "png", ".webp": "webp"}.get(p.suffix.lower(), "jpeg")
                    images.append({"type": "image_url", "image_url": {
                        "url": f"data:image/{mime};base64," + base64.b64encode(p.read_bytes()).decode(), "detail": "low"}})
        w = self.weather()
        text = CHECK_PROMPT.format(photos=" (photos of the pieces are attached)" if images else "",
                                   pieces=pieces, closet=closet or "(none)",
                                   weather=f"Today's weather in Singapore: {w}.\n" if w else "")
        content = [{"type": "text", "text": text}] + images[:8] if images else text
        return [{"role": "system", "content": "You reply with JSON only."},
                {"role": "user", "content": content}], bool(images)

    def check_outfit(self):
        """Touch: ask the AI whether the outfit on the board works (in the background)."""
        if self.checking:
            return ""
        if self.ai is None:
            return "The stylist isn't available."
        msgs, vision = self.check_messages()
        if not msgs:
            return "Put at least two pieces on the board first."
        self.checking = True
        self.emit()

        def run():
            try:
                self.set_check(self.ai(msgs, vision=vision))
            finally:
                self.checking = False
                self.emit()
        threading.Thread(target=run, name="match-check", daemon=True).start()
        return ""

    def set_check(self, text):
        """Store the AI's verdict for the outfit on the board; returns what to say."""
        j = first_json(text if isinstance(text, str) else "")
        if not j:
            self.check = {}
            self.status = "The stylist couldn't check it. Try again in a moment."
            self.emit()
            return self.status
        try:
            score = max(1, min(10, int(round(float(j.get("score") or 5)))))
        except (TypeError, ValueError):
            score = 5
        swap = j.get("swap") if isinstance(j.get("swap"), dict) else {}
        sw = self.by_id(str(swap.get("id") or ""))
        if sw and self.outfit.get(sw["cat"]) == sw["id"]:
            sw = None
        self.check = {"key": self._key(), "score": score, "verdict": str(j.get("verdict") or "")[:40],
                      "notes": str(j.get("notes") or "")[:300], "swap_id": sw["id"] if sw else "",
                      "swap_name": sw["name"] if sw else "", "swap_why": str(swap.get("why") or "")[:160] if sw else ""}
        self.status = ""
        self.emit()
        say = f"{self.check['verdict'] or 'Score'}: {score} out of 10. {self.check['notes']}"
        if sw:
            say += f" Try the {sw['name'].lower()} instead."
        return say

    def check_apply(self):
        """Use the swap the match check suggested."""
        sw = self.by_id(self.check.get("swap_id", ""))
        if not sw:
            return ""
        self.put(sw["id"])
        return f"Swapped in the {sw['name'].lower()}."

    def check_payload(self):
        """For the voice service, which asks the AI itself."""
        msgs, vision = self.check_messages()
        return {"messages": msgs or [], "vision": vision, "say": ""}

    def closet_for_ai(self):
        """For the voice service, which asks the AI itself."""
        return {"items": [dict(i) for i in self.items], "weather": self.weather(), "say": ""}

    def scan(self, jpeg_b64):
        """From the phone page: name and sort one photo. Returns a dict or {}."""
        if self.ai is None or not jpeg_b64:
            return {}
        msg = [{"role": "user", "content": [
            {"type": "text", "text": SCAN_PROMPT},
            {"type": "image_url", "image_url": {"url": "data:image/jpeg;base64," + jpeg_b64}}]}]
        j = first_json(self.ai(msg, vision=True))
        if not j:
            return {}
        return {"name": str(j.get("name") or "")[:50],
                "category": j.get("category") if j.get("category") in CATS else None,
                "formality": max(1, min(5, int(round(float(j.get("formality") or 3))))),
                "season": j.get("season") if j.get("season") in ("warm", "cool", "all") else "all",
                "tags": [str(t)[:20] for t in (j.get("tags") or [])[:4]],
                "size": _clamp_scale(j.get("size"), default_scale(str(j.get("name") or ""), j.get("category")))}

    # ---------- saved looks ----------
    def save_look(self):
        o = {c: self.outfit[c] for c in CATS if self.by_id(self.outfit.get(c))}
        if not o:
            return "There's nothing to save yet."
        with self._lock:
            if o not in self.saved:
                self.saved.append(o)
            self._save()
        self.emit()
        return "Outfit saved."

    def wear(self, index):
        try:
            o = self.saved[int(index)]
        except (IndexError, ValueError, TypeError):
            return "I can't find that outfit."
        self.apply(list(o.values()), "One of your saved looks.")
        return ""

    def unsave(self, index):
        with self._lock:
            try:
                self.saved.pop(int(index))
            except (IndexError, ValueError, TypeError):
                return ""
            self._save()
        self.emit()
        return ""

    # ---------- the closet ----------
    def delete(self, id_):
        with self._lock:
            it = self.by_id(id_)
            if not it:
                return "I can't find that piece."
            self.items.remove(it)
            for o in self.saved:
                for k in [k for k, v in o.items() if v == id_]:
                    del o[k]
            self.saved = [o for o in self.saved if o]
            if self.outfit.get(it["cat"]) == id_:
                self.outfit.pop(it["cat"])
            for key in ("photo", "side"):
                if it.get(key) and not (key == "photo" and it.get("src") == "starter"):
                    try:
                        (PHOTOS / it[key]).unlink()
                    except OSError:
                        pass
            self._save()
        self.emit()
        return f"Removed the {it['name'].lower()}."

    def add_starter(self, quiet=False):
        n = 0
        with self._lock:
            for name, cat, kind, color, f, season, tags in STARTER:
                id_ = slug(name)
                if self.by_id(id_):
                    continue
                photo = id_ + ".svg"
                (PHOTOS / photo).write_text(garment_svg(kind, color))
                self.items.append({"id": id_, "name": name, "cat": cat, "color": color, "f": f, "season": season,
                                   "tags": tags, "cut": True, "photo": photo, "src": "starter"})
                n += 1
            if not quiet:
                if not self.outfit:
                    self.outfit = self.curate({})
                    self.why = self.note(self.outfit)
                self._save()
        if not quiet:
            self.emit()
        return f"Added {n} starter pieces." if n else "All the starter pieces are already in your closet."

    def add_item(self, body):
        """From the phone page (server thread): {name, cat, color, photo: data URL, cut, f, season, tags}."""
        name = str(body.get("name") or "").strip()[:60]
        cat = body.get("cat")
        if not name or cat not in CATS:
            return False, "Give it a name and a type."
        if len(self.items) >= MAX_ITEMS:
            return False, "Your closet is full."
        m = re.match(r"data:image/(webp|png|jpeg);base64,(.+)$", str(body.get("photo") or ""), re.S)
        photo = ""
        if m:
            data = base64.b64decode(m.group(2), validate=False)
            if len(data) > 4 * 1024 * 1024:
                return False, "That picture is too big."
            id_ = "p" + format(int(time.time() * 1000), "x") + format(random.randrange(16**4), "04x")
            photo = f"{id_}.{'jpg' if m.group(1) == 'jpeg' else m.group(1)}"
            (PHOTOS / photo).write_bytes(data)
        else:
            id_ = "p" + format(int(time.time() * 1000), "x") + format(random.randrange(16**4), "04x")
        side, side_cut = self._save_photo(body.get("side"), id_ + "-side")
        color = body.get("color") if re.fullmatch(r"#[0-9a-fA-F]{6}", str(body.get("color") or "")) else "#888888"
        try:
            f = max(1, min(5, int(round(float(body.get("f") or 3)))))
        except (TypeError, ValueError):
            f = 3
        item = {"id": id_, "name": name, "cat": cat, "color": color, "photo": photo, "cut": bool(body.get("cut") and photo),
                "scale": _clamp_scale(body.get("scale"), default_scale(name, cat)),
                "side": side, "side_cut": bool(body.get("side_cut") and side),
                "f": f, "season": body.get("season") if body.get("season") in ("warm", "cool", "all") else "all",
                "tags": [str(t)[:20] for t in (body.get("tags") or [])[:4]], "src": "phone"}
        with self._lock:
            self.items.append(item)
            if not self.by_id(self.outfit.get(cat)):
                self.outfit[cat] = id_
            self._save()
        self.emit()
        log.info("added %s: %s", cat, name)
        return True, id_

    def _save_photo(self, data_url, stem):
        """A data URL from the phone -> a file in photos/ ("" if there's none or it's bad)."""
        m = re.match(r"data:image/(webp|png|jpeg);base64,(.+)$", str(data_url or ""), re.S)
        if not m:
            return "", False
        data = base64.b64decode(m.group(2), validate=False)
        if len(data) > 4 * 1024 * 1024:
            return "", False
        name = f"{stem}.{'jpg' if m.group(1) == 'jpeg' else m.group(1)}"
        (PHOTOS / name).write_bytes(data)
        return name, True

    def set_side(self, id_, data_url, cut=False):
        """From the phone page: add (or replace) a piece's side-view photo."""
        it = self.by_id(id_)
        if not it:
            return False, "I can't find that piece."
        old = it.get("side")
        name, ok = self._save_photo(data_url, f"{id_}-side-{int(time.time()) % 100000}")
        if not ok:
            return False, "That isn't a picture I can use."
        with self._lock:
            it["side"], it["side_cut"] = name, bool(cut)
            self._save()
        if old and old != name:
            try:
                (PHOTOS / old).unlink()
            except OSError:
                pass
        self.emit()
        return True, name

    def photo_path(self, name):
        p = PHOTOS / str(name).split("/")[-1]
        return p if p.exists() else None
