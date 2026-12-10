"""Fast, predictable voice commands. No AI involved; runs in microseconds.

match(text) -> (command, args) or None. Anything that doesn't match goes to
the AI fallback (if enabled) as a normal question.
"""
import re

NUMBER_WORDS = {
    "zero": 0, "one": 1, "a": 1, "an": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6,
    "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "fifteen": 15,
    "twenty": 20, "thirty": 30, "forty": 40, "forty five": 45, "fifty": 50, "sixty": 60,
    "ninety": 90, "half an": 0.5, "half a": 0.5,
}
DAYS = {"monday": 0, "tuesday": 1, "wednesday": 2, "thursday": 3, "friday": 4, "saturday": 5, "sunday": 6}
PAGES = {"clock": "clock", "time": "clock", "music": "music", "spotify": "music", "now playing": "music",
         "lyrics": "lyrics", "rooms": "rooms", "lights": "rooms", "calendar": "calendar", "month": "calendar", "today": "calendar",
         "alarms": "alarms", "alarm": "alarms", "timers": "alarms", "agenda": "calendar", "watch": "watch", "tv": "watch",
         "focus": "focus", "pomodoro": "focus", "tasks": "tasks", "to do list": "tasks", "to-do list": "tasks",
         "todo list": "tasks", "notion": "tasks", "buses": "buses", "bus": "buses", "bus times": "buses", "to dos": "tasks", "list": "tasks"}


def _num(word):
    word = word.strip().lower()
    if re.fullmatch(r"\d+(\.\d+)?", word):
        return float(word)
    return NUMBER_WORDS.get(word)


def _clean(text):
    text = text.lower().strip()
    text = re.sub(r"\b(2d|2 d|to day|todays)\b", "today", text)
    text = re.sub(r"\b(2morrow|to morrow)\b", "tomorrow", text)
    text = re.sub(r"^(hey |hi |ok |okay )?(ori|aury|ory|orie|oree|jarvis|jervis|travis)[,.!]?\s*", "", text)
    text = re.sub(r"[^\w\s:'.%-]", " ", text)
    text = re.sub(r"\b(please|can you|could you|would you|for me|now)\b", " ", text)
    return re.sub(r"\s+", " ", text).strip(" .")


def parse_time(text):
    """'7', '7:30', '7 30', 'seven thirty', '6 am', '18:45', 'half past 7'."""
    t = text.lower().replace(".", "").strip()
    m = re.search(r"half past (\w+)", t)
    if m and _num(m.group(1)) is not None:
        hh, mm = int(_num(m.group(1))), 30
    else:
        m = re.search(r"(\d{1,2})(?:[: ](\d{2}))?\s*(am|pm|a m|p m)?", t)
        if m:
            hh, mm = int(m.group(1)), int(m.group(2) or 0)
        else:
            words = t.split()
            nums = [_num(w) for w in words if _num(w) is not None]
            if not nums:
                return None
            hh = int(nums[0])
            mm = int(nums[1]) if len(nums) > 1 and nums[1] < 60 else 0
        ampm = re.search(r"\b(am|pm|a m|p m|morning|evening|tonight|night)\b", t)
        if ampm:
            tag = ampm.group(1).replace(" ", "")
            if tag in ("pm", "evening", "tonight", "night") and hh < 12:
                hh += 12
            if tag in ("am", "morning") and hh == 12:
                hh = 0
    if not (0 <= hh < 24 and 0 <= mm < 60):
        return None
    return f"{hh:02d}:{mm:02d}"


def parse_duration(text):
    total = 0.0
    for amount, unit in re.findall(r"(\d+(?:\.\d+)?|half an|half a|an|a|one|two|three|four|five|six|seven|eight|nine|ten|"
                                   r"eleven|twelve|fifteen|twenty|thirty|forty five|forty|fifty|sixty|ninety)\s*"
                                   r"(hours?|hrs?|minutes?|mins?|seconds?|secs?)", text):
        n = _num(amount) or 0
        total += n * (3600 if unit.startswith("h") else 60 if unit.startswith("m") else 1)
    return int(total) or None


def parse_days(text):
    if "weekday" in text:
        return [0, 1, 2, 3, 4]
    if "weekend" in text:
        return [5, 6]
    if "every day" in text or "daily" in text:
        return list(range(7))
    return [d for name, d in DAYS.items() if name in text and ("every" in text or "on " + name in text)]


RULES = []


def rule(pattern):
    def wrap(fn):
        RULES.append((re.compile(pattern), fn))
        return fn
    return wrap


# ---------- music ----------
# ---------- wardrobe ----------
@rule(r"\bwhat (should|can|do) i wear\b(?:\s+(?:to|for|on)\s+(?:a |an |the |my )?(.+?))?(?: today| tomorrow| tonight)?\??$")
def _(m, t): return "wardrobe.style", {"vibe": (m.group(2) or "").strip() or ("today" if "tonight" not in t else "tonight")}

@rule(r"\b(?:dress me|style me|pick (?:me )?an outfit|choose (?:me )?an outfit|outfit idea|an outfit|what to wear)\s+(?:for|to)\s+(?:a |an |the |my )?(.+)$")
def _(m, t): return "wardrobe.style", {"vibe": m.group(1).strip()}

@rule(r"^(?:dress me|style me|pick (?:me )?an outfit|choose my outfit|what'?s my outfit)$")
def _(m, t): return "wardrobe.style", {"vibe": "today"}

@rule(r"\b(?:show|open)(?: me)?(?: my| the)? (?:wardrobe|closet|clothes|outfits?)\b|^wardrobe$")
def _(m, t): return "ui.page", {"page": "wardrobe"}

@rule(r"\b(?:shuffle|change)(?: my| the)? outfit\b|\b(?:new|another|different) outfit\b")
def _(m, t): return "wardrobe.shuffle", {}

@rule(r"\b(?:does|do) (?:this|it|my outfit|these|this outfit|everything) (?:match|go together|work|look good)|"
      r"\bcheck (?:my |this |the )?(?:outfit|look)\b|\bdo these go together\b|\bis this (?:outfit|look) (?:ok|okay|good)")
def _(m, t): return "wardrobe.check", {}

@rule(r"\b(?:next|another|different|other) look\b|\bshow me (?:another|a different) (?:look|one)\b")
def _(m, t): return "wardrobe.look", {"dir": 1}

@rule(r"\b(?:previous|last|go back to the (?:last|previous)) look\b")
def _(m, t): return "wardrobe.look", {"dir": -1}

@rule(r"\bsave (?:this |the |my )?(?:outfit|look)\b")
def _(m, t): return "wardrobe.save", {}

@rule(r"\bhow (?:do|can) i add (?:clothes|clothing|outfits|pieces|stuff to my wardrobe)|\badd (?:clothes|clothing) to (?:my |the )?wardrobe")
def _(m, t): return "wardrobe.help", {}

# ---------- background photos ----------
@rule(r"\b(add|upload|send|put)( some| my| more| new)? (photos?|pictures?|pics?)\b|how (do|can) i (add|upload|send|put) (photos?|pictures?|pics?)")
def _(m, t): return "ui.photo_help", {}

@rule(r"\b(next|another|different|new) (photo|picture|pic)\b|\bchange the (photo|picture|pic)\b")
def _(m, t): return "ui.photo", {"action": "next"}

@rule(r"\bshuffle (my |the )?(photos|pictures|pics|backgrounds?|wallpapers?)\b")
def _(m, t): return "ui.photo", {"name": ""}

@rule(r"^(pause|stop)( the)?( music| song| spotify)?$")
def _(m, t): return "music.pause", {}

@rule(r"^(resume|play|continue|unpause)( the)?( music| song| spotify)?$")
def _(m, t): return "music.play", {}

@rule(r"^(next|skip)( song| track| this| it)?$|^skip (this|it)( song)?$")
def _(m, t): return "music.next", {}

@rule(r"^(previous|last|go back|back)( song| track)?$")
def _(m, t): return "music.previous", {}

@rule(r"what('s| is) (this|playing|this song)|what song is (this|playing)|who sings this")
def _(m, t): return "music.what", {}

# ---------- DJ (Jarvis talks between songs) ----------
@rule(r"\b(stop|end|turn off|cancel|no more)( the)? (dj|deejay)( mode)?\b|\b(dj|deejay)( mode)? off\b|stop (being my|djing)")
def _(m, t): return "dj.stop", {}

@rule(r"^(?:can you |could you |will you )?(?:(?:play|start|put on|turn on)(?: the| my| a)? (?:dj|deejay)(?: mode| set)?|"
      r"(?:dj|deejay) mode(?: on)?|be (?:my|the|our) (?:dj|deejay)|dj for (?:me|us)|dj time|let'?s dj)"
      r"(?:\s*(?:with|for|of|playing)?\s*(?:something |some )?(.+?))?(?: please)?$")
def _(m, t):
    mood = (m.group(1) or "").strip()
    mood = re.sub(r"^(on|please|mode|tonight|now)$", "", mood)
    return "dj.start", {"mood": mood}

@rule(r"^(?:dj|deejay) (?:something |some )?(.+)$")
def _(m, t): return "dj.start", {"mood": m.group(1).strip()}

def music_request(q, shuffle=None):
    """Turn what follows "play" into a Spotify request: song, artist, album, playlist or liked songs."""
    q = re.sub(r"\s+(on|from|in) spotify$|\s+(please|for me)$", "", q.strip())
    q = re.sub(r"^(me |us )?(a |some |a little |a bit of |the song |the track )?", "", q)
    if re.fullmatch(r"(something|anything|some music|music|songs|a song|whatever)", q):
        return "music.request", {"kind": "liked", "shuffle": True}
    if re.fullmatch(r"(my )?(liked|saved|favou?rite)( songs| tracks| music)?|my (songs|music)", q):
        return "music.request", {"kind": "liked", "shuffle": True}
    m = re.fullmatch(r"(?:my |the )?(.+?) playlist", q) or re.fullmatch(r"(?:the )?playlist (?:called |named )?(.+)", q)
    if m:
        return "music.request", {"kind": "playlist", "query": m.group(1)}
    m = re.fullmatch(r"my (.+)", q)
    if m:
        return "music.request", {"kind": "playlist", "query": m.group(1)}
    m = re.fullmatch(r"(?:the )?album (?:called )?(.+)|(?:the )?(.+?) album", q)
    if m:
        return "music.request", {"kind": "album", "query": m.group(1) or m.group(2)}
    m = re.fullmatch(r"(?:songs|music|something|anything|stuff|tracks) (?:by|from) (.+)|(.+?) (?:songs|tracks)", q)
    if m:
        return "music.request", {"kind": "artist", "query": m.group(1) or m.group(2)}
    m = re.fullmatch(r"something (.+)|(.+?) (?:music|vibes|beats|songs)", q)
    if m:   # moods and genres: "something chill", "study music", "lofi beats"
        return "music.request", {"kind": "playlist", "query": (m.group(1) or m.group(2)) + (" music" if m.group(1) else "")}
    m = re.fullmatch(r"(.+?) by (.+)", q)
    if m:
        return "music.request", {"kind": "song", "query": f"{m.group(1)} {m.group(2)}"}
    return "music.request", {"query": q} | ({"shuffle": shuffle} if shuffle is not None else {})

APPS = r"youtube tv|youtube|netflix|disney ?plus|disney\+?"

@rule(r"^(?:can you |could you |will you )?(?:play|put on|throw on|blast|i want to (?:hear|listen to)|let'?s (?:hear|listen to)|"
      r"i wanna (?:hear|listen to)|listen to)\s+(?!(?:" + APPS + r")$)(.+)$")
def _(m, t):
    if re.fullmatch(r"(the )?(music|song|spotify)", m.group(1)):
        return "music.play", {}
    return music_request(m.group(1))

@rule(r"^shuffle (?!on$|off$)(.+)$")
def _(m, t):
    name, args = music_request(m.group(1))
    return name, {**args, "shuffle": True}

@rule(r"^(turn )?shuffle (on|off)$|^(turn )?(on|off) shuffle$")
def _(m, t): return "music.shuffle", {"on": "on" in (m.group(2) or m.group(4))}

# ---------- clock face ----------
@rule(r"\b(customi[sz]e|edit|change|personali[sz]e) (the |my )?clock( face)?\b|\bclock (settings|options)\b")
def _(m, t):
    if re.search(r"\b(face|style)\b", t) and re.search(r"\b(next|another|different|change)\b", t) and "customi" not in t:
        return "ui.clockface", {"face": "next"}
    return "ui.customise", {}

@rule(r"\b(bubble|bubbly|stacked|stack|minimal|simple|analogue|analog|digital|standby) clock( face)?\b|"
      r"\bclock face (to )?(bubble|bubbly|stacked|minimal|analogue|analog)\b")
def _(m, t):
    return "ui.clockface", {"face": (m.group(1) or m.group(4))}

@rule(r"\b(show|hide|turn on|turn off) (the )?(seconds|date|weather|widgets)( on the clock)?\b")
def _(m, t):
    return "ui.clockface", {"key": m.group(3), "value": m.group(1) in ("show", "turn on")}

@rule(r"\b(12|twelve|24|twenty four)[ -]hour (clock|time|mode)\b")
def _(m, t): return "ui.clockface", {"key": "h24", "value": m.group(1) in ("24", "twenty four")}

@rule(r"\b(bubbly|rounded|clean|tall|elegant) (clock )?font\b")
def _(m, t): return "ui.clockface", {"font": m.group(1)}

# ---------- app view ----------
@rule(r"\b(show|open)( me)?( all)?( the| my)? apps\b|\bapp (view|grid|list|library)\b|\ball apps\b")
def _(m, t): return "ui.apps", {}

# ---------- wallpaper (Liquid Glass) ----------
@rule(r"\b(wallpaper|background)\b")
def _(m, t):
    if re.search(r"\b(change|next|switch|another|different)\b", t):
        return "ui.wallpaper", {"mode": "next"}
    for word, mode in (("soft", "soft"), ("colour", "soft"), ("color", "soft"), ("gradient", "soft"), ("album", "album"), ("music", "album"), ("song", "album"), ("forest", "forest"),
                       ("photo", "photo"), ("picture", "photo"), ("off", "off"), ("no ", "off"), ("plain", "off"), ("auto", "auto")):
        if word in t:
            return "ui.wallpaper", {"mode": mode}
    return "ui.wallpaper", {"mode": "next"}

@rule(r"\b(liquid )?glass (clock|digits|mode|look|theme|style)\b|\bliquid glass\b|\b(make|turn) (it|the clock|everything) glass\b")
def _(m, t): return "ui.style", {"mode": "glass"}

@rule(r"\b(bubble|bubbly|original|normal|classic|old) (theme|style|look|clock|mode)\b|\b(turn off|no more|stop) (the )?(liquid )?glass\b")
def _(m, t): return "ui.style", {"mode": "bubble"}

@rule(r"\b(switch|change|swap) (the )?(theme|style)\b")
def _(m, t): return "ui.style", {"mode": "toggle"}

# ---------- Ori's own voice ----------
@rule(r"(change|switch|try|use)( to)?( a| your| another| the next| the)?( different| new| other| \w+)? voice|next voice")
def _(m, t):
    name = re.search(r"\b(ballad|verse|ash|cedar|marin|sage|coral|alloy|echo|shimmer)\b", t)
    return "voice.next", ({"name": name.group(1)} if name else {})

@rule(r"^(keep|i like) (this|that|the) voice")
def _(m, t): return "voice.keep", {}

# ---------- equaliser ----------
@rule(r"(bass boost|bass) (off|on)$|^(turn |switch )?(off|on) (the )?bass( boost)?$|^(normal|flat) (sound|eq|audio)$|^(no|remove the) bass( boost)?$")
def _(m, t):
    off = re.search(r"\b(off|normal|flat|no|remove)\b", t)
    return ("eq.off", {}) if off else ("eq.on", {})

@rule(r"(more|turn up the|boost the|increase the|crank the|pump up the) bass|bass(ier)? (up|louder)|^bass boost$")
def _(m, t): return "eq.more", {}

@rule(r"(less|turn down the|reduce the|lower the) bass|bass down")
def _(m, t): return "eq.less", {}

@rule(r"bass (to|at) (\d+)")
def _(m, t): return "eq.set", {"db": int(m.group(2))}

# ---------- volume ----------
@rule(r"(turn|volume) (it )?(up|louder)|^louder$|volume up")
def _(m, t): return "volume.up", {}

@rule(r"(turn|volume) (it )?(down|quieter)|^quieter$|^softer$|volume down")
def _(m, t): return "volume.down", {}

@rule(r"(set )?volume (to )?(\d+)")
def _(m, t): return "volume.set", {"level": int(m.group(3))}

@rule(r"^(mute|unmute)$")
def _(m, t): return "volume.mute", {}

# ---------- lights ----------
# ---------- screen theme (before scenes, so "dark mode" isn't a scene) ----------
@rule(r"^(switch to |turn on |go |use |enable )?(dark|light|day) mode$")
def _(m, t): return "ui.theme", {"mode": "dark" if m.group(2) == "dark" else "light"}

@rule(r"night mode")
def _(m, t):
    """'turn off night mode' = tonight; '…for good' / 'disable night mode' = the schedule off;
    '…schedule back on' / '…every night again' = the schedule on. Otherwise fall through."""
    off = re.search(r"\b(off|stop|exit|end|disable|never|don'?t|no more|cancel)\b", t)
    lasting = re.search(r"\b(for good|forever|permanently|completely|altogether|every night|schedule|"
                        r"automatically|any ?more|again|back)\b", t)
    if off and (lasting or re.search(r"\b(disable|never|don'?t)\b", t)):
        return "ui.night", {"mode": "never"}
    if not off and lasting:
        return "ui.night", {"mode": "schedule"}
    return None

@rule(r"night mode|(dim|darken) the (screen|display)|^goodnight|^good night|sleep mode")
def _(m, t): return "ui.night", {"mode": "off" if re.search(r"\b(off|stop|exit|end|disable)\b", t) else "on"}

@rule(r"^good morning\b|^morning( jarvis| ori)?$")
def _(m, t): return "briefing", {"greeting": True}

@rule(r"\b(morning|daily) (brief|briefing|update|rundown)\b|^brief me\b|\bbriefing\b|"
      r"how (does|do) (my|the) day look|what does my day look like|what'?s my day (like|looking like)|run me through (my|the) day")
def _(m, t): return "briefing", {}

@rule(r"(brighten|wake up) the (screen|display)")
def _(m, t): return "ui.night", {"mode": "off"}

@rule(r"^(turn |switch )?(on |off )?(the |all )?(the )?(lights?|everything)( on| off)?$")
def _(m, t):
    if not re.search(r"\b(on|off)\b", t):
        return None
    return ("lights.off" if re.search(r"\boff\b", t) else "lights.on"), {}

@rule(r"(\w+) (mode|scene)$|^(activate|start|set) (the )?(.+?) (scene|mode)$")
def _(m, t):
    name = m.group(5) if m.group(5) else m.group(1)
    return "scene.named", {"name": name}

@rule(r"^(turn|switch) (on|off) (the )?(.+)$|^(turn|switch) (the )?(.+) (on|off)$")
def _(m, t):
    if m.group(2):
        return "device.named", {"name": m.group(4), "on": m.group(2) == "on"}
    return "device.named", {"name": m.group(7), "on": m.group(8) == "on"}

# ---------- alarms & timers ----------
@rule(r"(stop|dismiss|turn off)( the)? (alarm|timer)|^(i'm up|im up)$")
def _(m, t): return "alarm.dismiss", {}

@rule(r"^snooze")
def _(m, t): return "alarm.snooze", {}

def wake_music(phrase):
    """'with music' -> liked songs; 'to my morning playlist' -> 'morning'; 'to Laufey' -> 'Laufey'."""
    q = re.sub(r"\b(please|on spotify|every ?day|on weekdays|on weekends|weekdays|weekends|tomorrow)\b", "", phrase).strip()
    if re.fullmatch(r"(some |a |my )?(music|songs?|tunes|spotify|liked songs|favou?rite songs|favou?rites|my music)", q):
        return "liked"
    q = re.sub(r"^(my |the |some )", "", q)
    return re.sub(r"\s+playlist$", "", q).strip() or "liked"

@rule(r"(set|create|make|wake me)( an| a)?( alarm)?( up)? (for|at) (.+)")
def _(m, t):
    rest, music = m.group(6), ""
    mm = re.search(r"\s+(?:with|to|playing)\s+(.+)$", rest)
    if mm and not re.match(r"(wake|get) ", mm.group(1)):
        rest, music = rest[:mm.start()], wake_music(mm.group(1))
    when = parse_time(rest)
    if not when:
        return None
    return "alarm.add", {"time": when, "days": parse_days(t)} | ({"music": music} if music else {})

@rule(r"(next alarm|when is my alarm|what time is my alarm|alarms? (are|is) set)")
def _(m, t): return "alarm.next", {}

@rule(r"(cancel|stop|delete) (the |my )?timer")
def _(m, t): return "timer.cancel", {}

@rule(r"(set |start )?(a |an )?timer (for )?(.+)|(.+) timer$")
def _(m, t):
    secs = parse_duration(t)
    return ("timer.start", {"seconds": secs}) if secs else None

# ---------- focus / pomodoro ----------
@rule(r"(start|begin)( a| the| my)? (pomodoro|focus( session| timer)?)|^focus( time| mode)?$|^pomodoro$")
def _(m, t): return "focus.start", {}

@rule(r"(pause|stop|end|cancel)( the| my)? (pomodoro|focus( session| timer)?)")
def _(m, t): return ("focus.pause" if m.group(1) == "pause" else "focus.stop"), {}

@rule(r"(show|open)( me)?( my| the)? (garden|forest)")
def _(m, t): return "focus.garden", {}

@rule(r"(take|start)( a)? break")
def _(m, t): return "focus.break", {}

# ---------- info ----------
@rule(r"what('s| is) the time|what time is it|^time$")
def _(m, t): return "time.now", {}

@rule(r"what('s| is) (the )?(date|day)|what day is it")
def _(m, t): return "date.today", {}

@rule(r"weather|temperature|is it (going to )?rain|how hot")
def _(m, t): return "weather.now", {}

# ---------- memory ----------
@rule(r"^(?:can you |please |could you )?remember to (.+)$")
def _(m, t): return "tasks.add", {"name": m.group(1), "due": ""}      # "remember to buy milk" is a to-do

@rule(r"^(?:can you |please |could you )?(?:remember|note|keep in mind|don'?t forget) (?:that )?(.+)$")
def _(m, t):
    if re.search(r"\bmy voice\b", m.group(1)):
        return None
    return "memory.add", {"text": m.group(1)}

@rule(r"what do you (?:remember|know)(?: about me)?|what have you (?:remembered|learned) about me|what('?s| is) in your memory")
def _(m, t): return "memory.list", {}

@rule(r"^(?:please )?(?:forget everything|forget all of it|wipe your memory|clear your memory|reset your memory)")
def _(m, t): return "memory.clear", {}

@rule(r"^(?:please )?forget (?:that |about )?(?!my voice)(.+)$")
def _(m, t): return "memory.forget", {"text": m.group(1)}

@rule(r"(tell|let|remind|warn|nudge) me when (to|i should|i need to|i have to|it'?s time to) (leave|go|head out)"
      r"(?: for (?:the |my )?bus)?(?: (?:from|at) (?:the )?(.+))?$")
def _(m, t): return "bus.watch", {"place": (m.group(4) or "").strip()}

# ---------- buses ----------
@rule(r"\b(when'?s|when is|where'?s|what time is|how long (till|until|for)|next)\b.*\bbus\b|\bbus (times?|timing)\b|\bmy bus\b")
def _(m, t):
    place = re.search(r"\b(?:from|at|near)\s+(?:the\s+|my\s+)?(\w+)", t)
    return "bus.next", {"place": place.group(1) if place else ""}

# ---------- tasks (Notion) ----------
TASKS = r"(?:my |the )?(?:tasks?|to ?-?do(?:s| list)?|todo list|list|notion)"

@rule(r"^(?:add|put|create)(?: a task)? (.+?) (?:to|on|in(?:to)?) " + TASKS + r"$|^(?:add|create|new) (?:a )?task (?:to |called )?(.+)$|^remind me to (.+?) (?:on|in) " + TASKS + r"$")
def _(m, t):
    name = m.group(1) or m.group(2) or m.group(3)
    due = ""
    if re.search(r"\b(today|tonight)\b", name):
        import datetime as _dt
        due = _dt.date.today().isoformat()
    elif re.search(r"\btomorrow\b", name):
        import datetime as _dt
        due = (_dt.date.today() + _dt.timedelta(days=1)).isoformat()
    name = re.sub(r"\s*\b(for |by |due )?(today|tonight|tomorrow)\b", "", name).strip()
    return "tasks.add", {"name": name, "due": due}

@rule(r"^(?:mark|tick off|check off|cross off|complete|finish)(?: the)? (.+?)(?: as)?(?: done| complete| finished)?(?: on " + TASKS + r")?$|^i(?: have|'ve)? (?:finished|done|completed) (?:the |my )?(.+)$")
def _(m, t):
    name = m.group(1) or m.group(2)
    if re.search(r"\b(pomodoro|focus|timer|alarm|break)\b", name):
        return None
    return "tasks.complete", {"name": name}

@rule(r"what(?:'s|s| is| are)? (?:on )?" + TASKS + r"|what (?:do i need|have i got|do i have) to do|what(?:'s| is) due|" + TASKS + r" for today|read (?:me )?" + TASKS)
def _(m, t): return "tasks.list", {"which": "all" if re.search(r"\ball\b|everything", t) else "today"}

CAL = (r"calendar|schedule|agenda|plan|plans|planned|planning|free|busy|events?|appointments?|meetings?|"
       r"what do i have|what have i got|do i have anything|anything on|what am i doing|what'?s happening|"
       r"what'?s on|my day|my morning|my afternoon|my evening|my week|am i doing anything|doing anything")

@rule(r"\b(" + CAL + r")\b")
def _(m, t):
    if re.search(r"\b(play|playlist|song|music|timer|alarm|task|to ?do|list)\b", t):
        return None   # "play my plans playlist", "what's on my to-do list"
    import datetime as _dt
    if "day after tomorrow" in t:
        return "calendar.day", {"offset": 2}
    if "tomorrow" in t:
        return "calendar.day", {"offset": 1}
    for name, d in DAYS.items():
        if re.search(r"\b" + name + r"\b", t):
            return "calendar.day", {"offset": (d - _dt.date.today().weekday()) % 7}
    return "calendar.day", {"offset": 0}

# ---------- video apps ----------
@rule(r"^(open|launch|start|put on|watch)( the)? (youtube tv|youtube|netflix|disney ?plus|disney\+?)( app)?$")
def _(m, t): return "app.open", {"name": m.group(3)}

@rule(r"^(close|exit|quit|stop)( the)? (youtube|netflix|disney ?plus|disney|app|video)$")
def _(m, t): return "app.close", {}

# ---------- screen ----------
@rule(r"^(show|open|go to)( the| my)? (.+?)( page| screen)?$")
def _(m, t):
    page = PAGES.get(m.group(3))
    return ("ui.page", {"page": page}) if page else None

@rule(r"(playful|typewriter|type|collage|stage|poster|music video) (lyrics|style|mode)|(change|switch|next) (the )?lyrics? style")
def _(m, t):
    name = {"typewriter": "type"}.get(m.group(1), m.group(1)) if m.group(1) else "next"
    return "ui.lyrics_style", {"name": name}

@rule(r"^(never ?mind|cancel|stop listening|forget it)$")
def _(m, t): return "noop", {}


def match(text):
    t = _clean(text)
    if not t:
        return None
    for pattern, fn in RULES:
        m = pattern.search(t)
        if m:
            out = fn(m, t)
            if out:
                return out
    return None
