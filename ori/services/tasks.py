"""Notion tasks: the same database the old Ori used.

Reads the old settings file (~/AIClock/config/ori_notion.json, or
~/.config/ori/keys/notion.json once the old app is retired). Its keys:
  token, database_id, title_property ("Name"), due_property ("Date"),
  status_property ("Status"), priority_property ("Priority"),
  category_property ("Category"), completed_status ("Done"),
  active_status ("Not started")

Checks Notion every minute; ticking a task off or adding one shows on screen
straight away and is sent to Notion in the background.
"""
import datetime as dt
import json
import logging
import queue
import threading
import urllib.error
import urllib.request
from pathlib import Path

from PySide6.QtCore import QObject, Signal

from ..core import config as core_config

log = logging.getLogger("tasks")
API = "https://api.notion.com/v1"
CACHE = core_config.STATE_DIR / "tasks_cache.json"

# Notion's option colours, readable on light and dark glass.
COLORS = {
    "default": "#8a9aa3", "gray": "#9b9a97", "brown": "#a87b5d", "orange": "#e08a3c",
    "yellow": "#d9a520", "green": "#4c9f6f", "blue": "#3f86c8", "purple": "#8f6bc7",
    "pink": "#c9609b", "red": "#d9534f",
}


def _plain(parts):
    return "".join(p.get("plain_text", "") for p in parts or [])


class TasksService(QObject):
    changed = Signal(list, str)   # tasks, status ("ok" | "offline" | "not_connected" | "error" | "loading")

    def __init__(self, cfg, net):
        super().__init__()
        self.cfg = cfg
        self.net = net
        self.items = self._load_cache()
        self._jobs = queue.Queue()
        self._wake = threading.Event()
        if cfg.get("enabled", True):
            threading.Thread(target=self._run, name="tasks", daemon=True).start()

    # ---------- public (any thread) ----------
    def refresh(self):
        self._wake.set()
        return ""

    def set_done(self, id, done=True):
        status = self._settings().get("completed_status", "Done") if done else \
            self._settings().get("active_status", "Not started")
        self.items = [dict(t, done=bool(done), status=status) if t["id"] == id else t for t in self.items]
        self.changed.emit(list(self.items), "ok")
        self._jobs.put(("done", (id, bool(done))))
        self._wake.set()
        return ""

    def add(self, name, due=""):
        name = (name or "").strip().rstrip(".")
        if not name:
            return "What should the task be?"
        temp = {"id": "new-" + str(len(self.items)), "name": name[:1].upper() + name[1:], "done": False,
                "status": "", "status_color": "", "due": due, "priority": "", "priority_color": "",
                "category": "", "category_color": "", "url": ""}
        self.items.append(temp)
        self.changed.emit(list(self.items), "ok")
        self._jobs.put(("add", (temp["name"], due)))
        self._wake.set()
        return f"Added {temp['name']} to your tasks."

    def find(self, words):
        """Best match for 'mark the essay as done'."""
        import difflib
        words = (words or "").casefold().strip()
        open_ = [t for t in self.items if not t["done"]]
        best = max(open_, key=lambda t: difflib.SequenceMatcher(None, words, t["name"].casefold()).ratio()
                   + (0.5 if words and words in t["name"].casefold() else 0), default=None)
        return best

    def complete_by_name(self, words):
        t = self.find(words)
        if not t:
            return "I couldn't find that task."
        self.set_done(t["id"], True)
        return f"Ticked off {t['name']}."

    def summary(self, which="today"):
        today = dt.date.today().isoformat()
        open_ = [t for t in self.items if not t["done"]]
        if which == "today":
            due = [t for t in open_ if t["due"] and t["due"] <= today]
            pick = due or open_
            lead = "Due today: " if due else "Nothing's due today. On your list: "
        else:
            pick, lead = open_, "On your list: "
        if not pick:
            return "Your task list is clear. Nice."
        names = [t["name"] for t in self._sorted(pick)[:4]]
        more = f", and {len(pick) - 4} more" if len(pick) > 4 else ""
        return lead + ", ".join(names) + more + "."

    # ---------- worker ----------
    def _settings(self):
        path = Path(self.cfg["notion_file"])
        try:
            return json.loads(path.read_text())
        except (OSError, ValueError):
            return {}

    def _api(self, method, path, token, body=None):
        req = urllib.request.Request(API + path, method=method,
                                     data=json.dumps(body).encode() if body is not None else None,
                                     headers={"Authorization": "Bearer " + token, "Notion-Version": "2022-06-28",
                                              "Content-Type": "application/json"})
        with urllib.request.urlopen(req, timeout=12) as resp:
            return json.loads(resp.read())

    def _run(self):
        while True:
            status = self._work()
            self._wake.wait(6 * 3600 if status == "not_connected" else int(self.cfg.get("poll_seconds", 60)))
            self._wake.clear()

    def _work(self):
        s = self._settings()
        token, db = (s.get("token") or "").strip(), (s.get("database_id") or "").strip()
        if not token or not db:
            self.changed.emit(self.items, "not_connected")
            return "not_connected"
        if not self.net.wait_online(20):
            self.changed.emit(self.items, "offline")
            return "offline"
        try:
            while True:   # send ticks and new tasks first
                try:
                    kind, arg = self._jobs.get_nowait()
                except queue.Empty:
                    break
                if kind == "done":
                    tid, done = arg
                    if tid.startswith("new-"):
                        continue
                    name = s.get("completed_status", "Done") if done else s.get("active_status", "Not started")
                    self._api("PATCH", f"/pages/{tid}", token, {"properties": {
                        s.get("status_property", "Status"): {"status": {"name": name}}}})
                elif kind == "add":
                    title, due = arg
                    props = {s.get("title_property", "Name"): {"title": [{"text": {"content": title[:2000]}}]}}
                    if due:
                        props[s.get("due_property", "Date")] = {"date": {"start": due}}
                    self._api("POST", "/pages", token, {"parent": {"database_id": db}, "properties": props})
            rows, cursor = [], None
            for _ in range(10):
                body = {"page_size": 100}
                if cursor:
                    body["start_cursor"] = cursor
                data = self._api("POST", f"/databases/{db}/query", token, body)
                rows += [self._shape(p, s) for p in data.get("results", [])]
                cursor = data.get("next_cursor")
                if not cursor:
                    break
            self.items = rows
            self._save_cache(rows)
            self.changed.emit(rows, "ok")
            return "ok"
        except urllib.error.HTTPError as exc:
            detail = exc.read()[:200].decode("utf-8", "replace")
            log.warning("Notion said %s: %s", exc.code, detail)
            self.changed.emit(self.items, "not_connected" if exc.code in (401, 403, 404) else "error")
            return "error"
        except Exception as exc:
            log.warning("Notion sync failed: %s", exc)
            self.changed.emit(self.items, "error")
            return "error"

    @staticmethod
    def _shape(page, s):
        props = page.get("properties", {})
        title = props.get(s.get("title_property", "Name"), {})
        if title.get("type") != "title":
            title = next((p for p in props.values() if p.get("type") == "title"), {})
        due = (props.get(s.get("due_property", "Date"), {}) or {}).get("date") or {}
        status_prop = props.get(s.get("status_property", "Status"), {}) or {}
        status = status_prop.get("status") or status_prop.get("select") or {}
        if status_prop.get("type") == "checkbox":
            status = {"name": "Done" if status_prop.get("checkbox") else "Not started"}
        prio = (props.get(s.get("priority_property", "Priority"), {}) or {}).get("select") or {}
        cat = (props.get(s.get("category_property", "Category"), {}) or {}).get("select") or {}
        name = status.get("name", "Not started")
        done_names = {"done", "completed", "complete", s.get("completed_status", "Done").casefold()}
        return {
            "id": page["id"], "name": _plain(title.get("title")) or "Untitled",
            "done": name.casefold() in done_names,
            "status": name, "status_color": COLORS.get(status.get("color", "default"), COLORS["default"]),
            "due": (due.get("start") or "")[:10],
            "priority": prio.get("name", ""), "priority_color": COLORS.get(prio.get("color", "default"), COLORS["default"]),
            "category": cat.get("name", ""), "category_color": COLORS.get(cat.get("color", "default"), COLORS["default"]),
            "url": page.get("url", ""),
        }

    @staticmethod
    def _sorted(items):
        return sorted(items, key=lambda t: (not t["due"], t["due"] or "9999", t["name"].casefold()))

    @staticmethod
    def _load_cache():
        try:
            data = json.loads(CACHE.read_text())
            return data if isinstance(data, list) else []
        except (OSError, ValueError):
            return []

    @staticmethod
    def _save_cache(rows):
        try:
            CACHE.parent.mkdir(parents=True, exist_ok=True)
            CACHE.write_text(json.dumps(rows))
        except OSError:
            pass
