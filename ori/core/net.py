"""One shared network monitor. Services wait on it instead of retrying blindly."""
import logging
import socket
import threading

log = logging.getLogger("net")


class NetworkMonitor:
    def __init__(self, interval=10):
        self.interval = interval
        self._online = threading.Event()
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._run, name="net", daemon=True)

    def start(self):
        self._check()
        self._thread.start()

    def stop(self):
        self._stop.set()

    @property
    def online(self):
        return self._online.is_set()

    def wait_online(self, timeout=None):
        return self._online.wait(timeout)

    def _check(self):
        ok = False
        for host in (("1.1.1.1", 53), ("8.8.8.8", 53)):
            try:
                with socket.create_connection(host, timeout=3):
                    ok = True
                    break
            except OSError:
                continue
        if ok:
            # DNS too: the old log was full of api.spotify.com lookup failures.
            try:
                socket.getaddrinfo("api.spotify.com", 443)
            except OSError:
                ok = False
        if ok != self._online.is_set():
            log.info("network %s", "online" if ok else "offline")
        (self._online.set if ok else self._online.clear)()

    def _run(self):
        while not self._stop.wait(self.interval if self.online else 4):
            self._check()
