"""Ori's memory: the conversation so far, lasting facts about you, and a diary.

Kept in ~/.local/share/ori/memory.json (on the Pi; nothing is stored anywhere else).
- conversation: the recent back-and-forth, so follow-ups make sense. Kept across pauses
  and restarts; a gap of over `session_gap` minutes starts a new conversation.
- facts: lasting things about you ("exam on 15 Dec", "likes lofi when studying"). Added
  when you say "remember that ...", or noticed by the AI after a conversation.
- diary: one line per past conversation ("Tue 9 Dec, 2:30 pm: planned revision for chem"),
  so "what did we talk about yesterday?" works.

When the AI is ChatGPT, the facts and recent diary go to OpenAI with each question so it
can use them. Say "forget everything" to wipe it all.
"""
import datetime as dt
import json
import logging
import re
import threading
import time

from ..core.config import DATA_DIR

log = logging.getLogger("memory")
FILE = DATA_DIR / "memory.json"

EXTRACT_PROMPT = """You maintain the long-term memory of Ori, a smart speaker in the user's bedroom.
Read the conversation and reply with ONE line of JSON:
{"facts": [new lasting facts about the user, each a short third-person sentence], "summary": "what this conversation was about, in under 12 words"}
Only keep things worth remembering for weeks: names of people and pets, school, subjects, exams and
deadlines with dates, likes and dislikes, routines, plans, goals. Never store passwords, codes,
addresses, phone numbers or health details. Don't repeat facts already known. Use [] if nothing new.
Today is {today}.
Already known:
{known}"""


class Memory:
    def __init__(self, cfg):
        self.cfg = cfg
        self.lock = threading.Lock()
        self.data = {"facts": [], "diary": [], "conversation": [], "last": 0}
        try:
            loaded = json.loads(FILE.read_text())
            if isinstance(loaded, dict):
                self.data.update(loaded)
        except (OSError, ValueError):
            pass

    # ---------- storage ----------
    def _save(self):
        try:
            FILE.parent.mkdir(parents=True, exist_ok=True)
            tmp = FILE.with_suffix(".tmp")
            tmp.write_text(json.dumps(self.data, ensure_ascii=False, indent=1))
            tmp.replace(FILE)
        except OSError as exc:
            log.warning("couldn't save memory: %s", exc)

    # ---------- the conversation ----------
    def conversation(self):
        """Recent turns, or [] if the last one was long ago (a new conversation)."""
        gap = float(self.cfg.get("session_gap", 30)) * 60
        with self.lock:
            if time.time() - self.data.get("last", 0) > gap:
                return []
            return list(self.data["conversation"])

    def new_session_if_idle(self, ask_ai):
        """Called before a question: if the previous conversation is over, write it to the
        diary (and pick up facts from it) in the background, and start fresh."""
        gap = float(self.cfg.get("session_gap", 30)) * 60
        with self.lock:
            old = list(self.data["conversation"])
            ended_at = self.data.get("last", 0)
            if not old or time.time() - ended_at <= gap:
                return
            self.data["conversation"] = []
            self._save()
        threading.Thread(target=self._digest, args=(old, ended_at, ask_ai), daemon=True).start()

    def add_turn(self, user, assistant):
        keep = int(self.cfg.get("conversation_turns", 10)) * 2
        with self.lock:
            conv = self.data["conversation"]
            conv += [{"role": "user", "content": user}, {"role": "assistant", "content": assistant}]
            self.data["conversation"] = conv[-keep:]
            self.data["last"] = time.time()
            self._save()

    def drop_last_question(self):
        with self.lock:
            self.data["last"] = time.time()

    # ---------- facts ----------
    def facts(self, dated=False):
        with self.lock:
            if not dated:
                return [f["text"] for f in self.data["facts"]]
            out = []
            for f in self.data["facts"]:
                try:
                    when = dt.date.fromisoformat(f.get("added", "")).strftime("%-d %b")
                    out.append(f"{f['text']} (noted {when})")
                except ValueError:
                    out.append(f["text"])
            return out

    def remember(self, text):
        text = text.strip().rstrip(".")
        if not text:
            return "What should I remember?"
        # Store it about "the user", so the AI doesn't read "my exam" as its own.
        for pat, rep_ in ((r"^my\b", "the user's"), (r"^i'?m\b", "the user is"), (r"^i am\b", "the user is"),
                          (r"^i\b", "the user"), (r"\bmy\b", "their"), (r"\bme\b", "them")):
            text = re.sub(pat, rep_, text, flags=re.I)
        text = text[0].upper() + text[1:]
        self._add_facts([text])
        return "Okay, I'll remember that."

    def _add_facts(self, facts):
        limit = int(self.cfg.get("max_facts", 80))
        with self.lock:
            known = {f["text"].casefold() for f in self.data["facts"]}
            for t in facts:
                t = str(t).strip()
                if t and t.casefold() not in known and len(t) < 200:
                    self.data["facts"].append({"text": t, "added": dt.date.today().isoformat()})
                    known.add(t.casefold())
            self.data["facts"] = self.data["facts"][-limit:]
            self._save()

    def forget(self, words):
        """'forget that my exam is on Friday' / 'forget about Mei': drop the closest facts."""
        words = (words or "").casefold().strip()
        if not words:
            return "What should I forget?"
        keys = [w for w in re.findall(r"[a-z0-9']+", words) if len(w) > 2 and w not in
                ("that", "the", "about", "my", "you", "and", "remember", "what")]
        with self.lock:
            before = len(self.data["facts"])
            self.data["facts"] = [f for f in self.data["facts"]
                                  if not keys or sum(k in f["text"].casefold() for k in keys) < max(1, len(keys) // 2)]
            gone = before - len(self.data["facts"])
            self._save()
        return f"Forgotten." if gone else "I didn't have anything about that."

    def forget_everything(self):
        with self.lock:
            self.data = {"facts": [], "diary": [], "conversation": [], "last": 0}
            self._save()
        return "Done. I've forgotten everything I knew about you."

    @staticmethod
    def _to_you(text):
        """'The user's exam is…' -> 'your exam is…' for reading back aloud."""
        for pat, rep_ in ((r"\bthe user's\b", "your"), (r"\bthe user is\b", "you're"), (r"\bthe user has\b", "you have"),
                          (r"\bthe user likes?\b", "you like"), (r"\bthe user\b", "you"), (r"\btheir\b", "your"),
                          (r"\bthem\b", "you")):
            text = re.sub(pat, rep_, text, flags=re.I)
        return text[0].lower() + text[1:] if text else text

    def what_i_know(self):
        facts = [self._to_you(f) for f in self.facts()]
        if not facts:
            return "I don't know much about you yet. Tell me things, or say remember that, and I'll keep them."
        if len(facts) <= 4:
            return "I remember that " + "; ".join(facts) + "."
        return (f"I remember {len(facts)} things. The latest: "
                + "; ".join(facts[-4:]) + ".")

    # ---------- the prompt ----------
    def context(self, small=False):
        """Text added to the AI's instructions: today's date, what Ori knows, recent diary."""
        now = dt.datetime.now()
        parts = [f"It is {now:%A %-d %B %Y, %-I:%M %p}."]
        facts = self.facts(dated=True)[-(15 if small else 60):]
        if facts:
            parts.append("What you know about the user (use it naturally, don't list it):\n- " + "\n- ".join(facts))
        with self.lock:
            diary = self.data["diary"][-(3 if small else 10):]
        if diary:
            parts.append("Earlier conversations:\n- " + "\n- ".join(diary))
        return "\n".join(parts)

    # ---------- learning from a finished conversation ----------
    def _digest(self, conv, ended_at, ask_ai):
        if not self.cfg.get("learn", True) or not conv:
            return
        text = "\n".join(f"{'User' if t['role'] == 'user' else 'Ori'}: {t['content']}" for t in conv)
        prompt = EXTRACT_PROMPT.replace("{today}", dt.date.today().isoformat()) \
                               .replace("{known}", "\n".join("- " + f for f in self.facts()[-60:]) or "(nothing yet)")
        raw = ask_ai([{"role": "system", "content": prompt}, {"role": "user", "content": text}])
        if not raw:
            return
        m = re.search(r"\{.*\}", raw, re.S)
        try:
            data = json.loads(m.group(0)) if m else {}
        except ValueError:
            data = {}
        facts = [f for f in data.get("facts", []) if isinstance(f, str)]
        if facts:
            self._add_facts(facts)
            log.info("learned: %s", "; ".join(facts))
        summary = str(data.get("summary") or "").strip()
        if summary:
            when = dt.datetime.fromtimestamp(ended_at)
            with self.lock:
                self.data["diary"].append(f"{when:%a %-d %b, %-I:%M %p}: {summary}")
                self.data["diary"] = self.data["diary"][-int(self.cfg.get("max_diary", 60)):]
                self._save()
