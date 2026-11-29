"""Google Calendar, read-only list of the next few days.

When the token is expired or revoked (the old log had ~1,200 invalid_grant
errors) Ori shows a calm "Sign in again" state and stops retrying, instead of
failing every minute. Fix it with:  python3 -m ori.tools.google_signin
"""
import datetime as dt
import logging
import threading
from pathlib import Path

from PySide6.QtCore import QObject, Signal

log = logging.getLogger("calendar")
SCOPES = ["https://www.googleapis.com/auth/calendar.readonly",
          "https://www.googleapis.com/auth/calendar.events"]


class CalendarService(QObject):
    changed = Signal(list, str)   # events, status ("ok" | "needs_signin" | "offline" | "error")

    def __init__(self, cfg, net):
        super().__init__()
        self.cfg = cfg
        self.net = net
        self.events = []
        today = dt.date.today()
        self.view = (today.year, today.month)   # month shown on the Calendar page
        self._wake = threading.Event()
        if cfg.get("enabled", True):
            threading.Thread(target=self._run, name="calendar", daemon=True).start()

    def refresh(self):
        self._wake.set()

    def show_month(self, year, month):
        """The Calendar page moved to another month; fetch it."""
        year, month = int(year), int(month)
        if (year, month) != self.view:
            self.view = (year, month)
            self._wake.set()

    def _window(self):
        """Today + the next few days, plus the whole month on screen (with a week either side)."""
        tz = dt.datetime.now().astimezone().tzinfo
        today = dt.datetime.now(tz).replace(hour=0, minute=0, second=0, microsecond=0)
        y, m = self.view
        month_start = dt.datetime(y, m, 1, tzinfo=tz)
        next_month = dt.datetime(y + (m == 12), m % 12 + 1, 1, tzinfo=tz)
        start = min(today, month_start - dt.timedelta(days=7))
        end = max(today + dt.timedelta(days=int(self.cfg.get("days", 3))), next_month + dt.timedelta(days=14))
        return start, end

    def today_summary(self):
        return self.day_summary(0)

    def day_summary(self, offset=0):
        day = (dt.date.today() + dt.timedelta(days=int(offset))).isoformat()
        word = "today" if int(offset) == 0 else "tomorrow" if int(offset) == 1 else "that day"
        todays = [e for e in self.events if e["date"] <= day <= (e["end"] or e["date"])]
        if not todays:
            return f"Nothing on your calendar {word}. You're free."
        parts = [f"{e['title']} at {e['time']}" if e["time"] else e["title"] for e in todays[:4]]
        more = f", and {len(todays) - 4} more" if len(todays) > 4 else ""
        return f"{word.capitalize()} you have " + ", ".join(parts) + more + "."

    def _run(self):
        while True:
            status = self._fetch()
            # Normal: every 10 min. Signed out: every 6 h (or when refresh() is called).
            self._wake.wait(6 * 3600 if status == "needs_signin" else 600)
            self._wake.clear()

    def _creds(self):
        from google.oauth2.credentials import Credentials
        from google.auth.transport.requests import Request
        path = Path(self.cfg["token_file"])
        if not path.exists():
            return None
        creds = Credentials.from_authorized_user_file(str(path))
        if creds.expired and creds.refresh_token:
            creds.refresh(Request())
            path.write_text(creds.to_json())
            path.chmod(0o600)
        return creds if creds.valid else None

    def _fetch(self):
        if not self.net.wait_online(20):
            self.changed.emit(self.events, "offline")
            return "offline"
        try:
            creds = self._creds()
            if creds is None:
                self.changed.emit([], "needs_signin")
                return "needs_signin"
            from googleapiclient.discovery import build
            service = build("calendar", "v3", credentials=creds, cache_discovery=False)
            start, end = self._window()
            items, page = [], None
            while True:
                res = service.events().list(
                    calendarId="primary", timeMin=start.isoformat(), timeMax=end.isoformat(),
                    singleEvents=True, orderBy="startTime", maxResults=250, pageToken=page,
                ).execute()
                items += res.get("items", [])
                page = res.get("nextPageToken")
                if not page or len(items) > 1000:
                    break
            self.events = [self._shape(e) for e in items if e.get("status") != "cancelled"]
            self.changed.emit(self.events, "ok")
            return "ok"
        except Exception as exc:
            text = str(exc)
            if "invalid_grant" in text or "expired or revoked" in text:
                log.warning("Google token expired or revoked; showing sign-in prompt")
                self.changed.emit([], "needs_signin")
                return "needs_signin"
            log.warning("calendar fetch failed: %s", exc)
            self.changed.emit(self.events, "error")
            return "error"

    @staticmethod
    def _shape(e):
        start = e.get("start", {})
        end = e.get("end", {})
        if "dateTime" in start:
            s = dt.datetime.fromisoformat(start["dateTime"]).astimezone()
            f = dt.datetime.fromisoformat(end.get("dateTime", start["dateTime"])).astimezone()
            date, time, until = s.date().isoformat(), s.strftime("%H:%M"), f.strftime("%H:%M")
            last = f.date().isoformat() if f.date() > s.date() else ""
        else:
            # All-day: Google's end date is exclusive, so the last day is the day before.
            date, time, until = start.get("date", ""), "", ""
            try:
                last = (dt.date.fromisoformat(end.get("date")) - dt.timedelta(days=1)).isoformat()
                last = last if last > date else ""
            except (TypeError, ValueError):
                last = ""
        return {"id": e.get("id", ""), "title": e.get("summary") or "(No title)",
                "date": date, "end": last, "time": time, "until": until,
                "location": e.get("location") or "", "color": e.get("colorId") or ""}
