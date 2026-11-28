"""The single command layer. Touch, knobs and voice all call dispatch().

Handlers must be thread-safe: they either talk to a service (which runs its
own worker) or emit a Qt signal (which Qt queues onto the UI thread).
"""
import logging
import threading

log = logging.getLogger("commands")


class Dispatcher:
    def __init__(self):
        self._handlers = {}
        self._lock = threading.Lock()

    def register(self, name, handler, help_text=""):
        with self._lock:
            self._handlers[name] = (handler, help_text)

    def names(self):
        return sorted(self._handlers)

    def dispatch(self, name, args=None):
        args = dict(args or {})
        entry = self._handlers.get(name)
        if entry is None:
            log.warning("unknown command %s", name)
            return {"ok": False, "error": f"unknown command {name}"}
        try:
            result = entry[0](**args)
            if isinstance(result, dict):
                result.setdefault("ok", True)
                return result
            return {"ok": True, "say": result if isinstance(result, str) else ""}
        except Exception as exc:  # a failing command must never take down the UI
            log.exception("command %s failed", name)
            return {"ok": False, "error": str(exc)}
