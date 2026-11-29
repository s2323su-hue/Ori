"""Copy a Google/YouTube sign-in from Ori's sign-in Chromium into Ori's built-in browser.

Google blocks signing in inside app-embedded browsers, but not in Chromium. So you
sign in once in Chromium (opened with --password-store=basic, which means its
cookies are encrypted with Chromium's fixed fallback key), and Ori reads those
cookies and hands them to its own browser profile.

Only cookies for Google and YouTube are copied. Nothing leaves the Pi.
"""
import hashlib
import logging
import shutil
import sqlite3
import subprocess
import tempfile
from datetime import datetime, timezone
from pathlib import Path

log = logging.getLogger("cookies")

DOMAINS = ("google.com", "youtube.com", "google.com.sg", "accounts.google.com", "googleusercontent.com")
# Chromium's Linux fallback key when no keyring is used ("v10" cookies).
_KEY = hashlib.pbkdf2_hmac("sha1", b"peanuts", b"saltysalt", 1, 16)
_IV = b" " * 16
_EPOCH_DELTA = 11644473600   # seconds between 1601-01-01 and 1970-01-01


def _aes_decrypt(data):
    try:
        from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
        d = Cipher(algorithms.AES(_KEY), modes.CBC(_IV)).decryptor()
        out = d.update(data) + d.finalize()
    except ImportError:   # no Python crypto library: use the openssl command instead
        out = subprocess.run(["openssl", "enc", "-d", "-aes-128-cbc", "-nopad", "-K", _KEY.hex(), "-iv", _IV.hex()],
                             input=data, capture_output=True, check=True).stdout
    pad = out[-1] if out else 0
    return out[:-pad] if 0 < pad <= 16 else out


def _find_db(profile_dir):
    for rel in ("Default/Network/Cookies", "Default/Cookies"):
        p = Path(profile_dir) / rel
        if p.exists():
            return p
    return None


def read_cookies(profile_dir):
    """Returns a list of dicts for Google/YouTube cookies in a Chromium profile."""
    db = _find_db(profile_dir)
    if db is None:
        raise FileNotFoundError("no Chromium cookie file found; did the sign-in browser open?")
    with tempfile.TemporaryDirectory() as tmp:
        copy = Path(tmp) / "Cookies"
        shutil.copy2(db, copy)                 # Chromium may still hold a lock on the original
        con = sqlite3.connect(copy)
        try:
            version = 0
            try:
                version = int(con.execute("SELECT value FROM meta WHERE key='version'").fetchone()[0])
            except Exception:
                pass
            rows = con.execute(
                "SELECT host_key, name, value, encrypted_value, path, expires_utc, is_secure, is_httponly, samesite "
                "FROM cookies").fetchall()
        finally:
            con.close()

    cookies = []
    for host, name, value, enc, path, expires, secure, httponly, samesite in rows:
        h = host.lstrip(".")
        if not any(h == d or h.endswith("." + d) for d in DOMAINS):
            continue
        if not value and enc:
            if enc[:3] != b"v10":
                log.warning("cookie %s uses a keyring key; can't read it", name)
                continue
            plain = _aes_decrypt(enc[3:])
            if version >= 24:
                plain = plain[32:]        # newer Chromium puts a hash of the domain first
            value = plain.decode("utf-8", "replace")
        when = None
        if expires:
            when = datetime.fromtimestamp(expires / 1_000_000 - _EPOCH_DELTA, tz=timezone.utc)
        cookies.append({"domain": host, "name": name, "value": value, "path": path or "/",
                        "secure": bool(secure), "httponly": bool(httponly), "samesite": samesite, "expires": when})
    return cookies


def push_to_profile(profile, cookies):
    """Put cookies into a Qt WebEngine profile's cookie store. Returns how many."""
    from PySide6.QtCore import QByteArray, QDateTime, QUrl
    from PySide6.QtNetwork import QNetworkCookie
    store = profile.cookieStore()
    n = 0
    for c in cookies:
        qc = QNetworkCookie(QByteArray(c["name"].encode()), QByteArray(c["value"].encode()))
        qc.setDomain(c["domain"])
        qc.setPath(c["path"])
        qc.setSecure(c["secure"])
        qc.setHttpOnly(c["httponly"])
        if c["expires"]:
            qc.setExpirationDate(QDateTime.fromSecsSinceEpoch(int(c["expires"].timestamp())))
        try:
            policy = {0: QNetworkCookie.SameSite.None_, 1: QNetworkCookie.SameSite.Lax,
                      2: QNetworkCookie.SameSite.Strict}.get(c["samesite"], QNetworkCookie.SameSite.Default)
            qc.setSameSitePolicy(policy)
        except AttributeError:
            pass
        store.setCookie(qc, QUrl("https://" + c["domain"].lstrip(".") + "/"))
        n += 1
    return n
