"""Local Unix socket so the voice service (and your own scripts) can talk to
the UI. One JSON object per line in each direction.

  -> {"cmd": "music.next", "args": {}}
  <- {"ok": true, "say": "Skipping."}

  -> {"event": "voice", "state": "listening", "text": ""}
  <- {"ok": true}

Replaces the /tmp JSON-file bridge.
"""
import json
import logging
import os
import socket
import threading

log = logging.getLogger("ipc")


class IPCServer:
    def __init__(self, path, dispatcher, on_event):
        self.path = str(path)
        self.dispatcher = dispatcher
        self.on_event = on_event
        self._sock = None

    def start(self):
        try:
            os.unlink(self.path)
        except FileNotFoundError:
            pass
        self._sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self._sock.bind(self.path)
        os.chmod(self.path, 0o600)
        self._sock.listen(4)
        threading.Thread(target=self._accept, name="ipc", daemon=True).start()
        log.info("listening on %s", self.path)

    def _accept(self):
        while True:
            try:
                conn, _ = self._sock.accept()
            except OSError:
                return
            threading.Thread(target=self._serve, args=(conn,), daemon=True).start()

    def _serve(self, conn):
        with conn, conn.makefile("rwb") as stream:
            for raw in stream:
                try:
                    msg = json.loads(raw)
                    if "event" in msg:
                        self.on_event(msg)
                        reply = {"ok": True}
                    else:
                        reply = self.dispatcher.dispatch(msg.get("cmd", ""), msg.get("args"))
                except Exception as exc:
                    reply = {"ok": False, "error": str(exc)}
                stream.write((json.dumps(reply) + "\n").encode())
                stream.flush()


class IPCClient:
    """Used by the voice service. Reconnects on demand."""

    def __init__(self, path, timeout=8):
        self.path = str(path)
        self.timeout = timeout
        self._lock = threading.Lock()
        self._sock = None
        self._stream = None

    def _connect(self):
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        sock.settimeout(self.timeout)
        sock.connect(self.path)
        self._sock, self._stream = sock, sock.makefile("rwb")

    def send(self, payload):
        with self._lock:
            for attempt in (1, 2):
                try:
                    if self._sock is None:
                        self._connect()
                    self._stream.write((json.dumps(payload) + "\n").encode())
                    self._stream.flush()
                    line = self._stream.readline()
                    if not line:
                        raise ConnectionError("closed")
                    return json.loads(line)
                except (OSError, ConnectionError, ValueError):
                    self._sock = self._stream = None
                    if attempt == 2:
                        return {"ok": False, "error": "Ori display isn't running"}

    def command(self, name, **args):
        return self.send({"cmd": name, "args": args})

    def event(self, **payload):
        payload.setdefault("event", "voice")
        return self.send(payload)
