"""Railweft accounts. One bounded WSGI process, one private SQLite data directory."""

from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
from dataclasses import dataclass
import hashlib
import hmac
import json
import os
from pathlib import Path
import re
import secrets
import sqlite3
import threading
import time

import progress

ADDRESS = re.compile(
    r"[a-z0-9_%+-]+(?:\.[a-z0-9_%+-]+)*@"
    r"(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}", re.ASCII
)
SESSION = re.compile(r"[A-Za-z0-9_-]{43}", re.ASCII)
FIVE_MINUTES = 300
SESSION_HOURS = 12
REMEMBER_DAYS = 30
MAX_BODY = 24 * 1024
ACTIONS = {"send", "bind", "login", "reset", "me", "sync", "logout", "delete"}
PUBLIC = {"send", "bind", "login", "reset"}


class Problem(Exception):
    def __init__(self, kind, status=400, retry=0):
        self.kind, self.status, self.retry = kind, status, retry


def password_hash(password, salt):
    return hashlib.scrypt(password, salt=salt, n=2**15, r=8, p=3, dklen=32, maxmem=64 * 1024**2)


def email_of(data):
    value = data.get("email")
    if not isinstance(value, str) or not value.isascii():
        raise Problem("email")
    value = value.strip().lower()
    if len(value) > 254 or len(value.split("@")[0]) > 64 or not ADDRESS.fullmatch(value):
        raise Problem("email")
    return value


def email_hint(address):
    user, domain = address.split("@")
    return user[0] + "***@" + domain[0] + "***." + domain.split(".")[-1][:8]


def password_of(data):
    value = data.get("password")
    if not isinstance(value, str) or len(value) < 10 or len(value.encode()) > 128 or not value.strip():
        raise Problem("password")
    return value.encode()


def key_for(folder):
    file = folder / "account.key"
    if not file.exists():
        if (folder / "accounts.db").exists():
            raise RuntimeError("Missing account key")
        with file.open("xb") as out:
            out.write(secrets.token_bytes(32))
    key = file.read_bytes()
    if len(key) != 32:
        raise RuntimeError("Invalid account key")
    return key


@dataclass
class Challenge:
    value: bytes
    until: int
    user: str | None
    attempts: int = 5


class Accounts:
    def __init__(self, folder, sender, *, clock=time.time, derive=password_hash, dispatch=None):
        folder.mkdir(mode=0o700, parents=True, exist_ok=True)
        self.key = key_for(folder)
        self.db = folder / "accounts.db"
        self.sender, self.clock, self.derive = sender, clock, derive
        self._pins = {}
        self._pin_lock = threading.RLock()
        self._jobs = threading.BoundedSemaphore(8)
        self._hashing = threading.BoundedSemaphore(2)
        self._pool = ThreadPoolExecutor(max_workers=2)
        self._dispatch = dispatch or self._pool.submit
        with self.tx() as db:
            db.executescript("""
                CREATE TABLE IF NOT EXISTS users (
                  uid TEXT PRIMARY KEY, address_tag BLOB NOT NULL UNIQUE, hint TEXT NOT NULL,
                  salt BLOB NOT NULL, verifier BLOB NOT NULL, records TEXT NOT NULL DEFAULT '{}',
                  synced INTEGER NOT NULL DEFAULT 0, created INTEGER NOT NULL);
                CREATE TABLE IF NOT EXISTS sessions (
                  handle BLOB PRIMARY KEY, uid TEXT NOT NULL REFERENCES users(uid) ON DELETE CASCADE,
                  created INTEGER NOT NULL, expires INTEGER NOT NULL);
                CREATE INDEX IF NOT EXISTS by_user ON sessions(uid, created);
                CREATE INDEX IF NOT EXISTS by_expiry ON sessions(expires);
                CREATE TABLE IF NOT EXISTS quotas (
                  action TEXT NOT NULL, source BLOB NOT NULL, target BLOB NOT NULL, at INTEGER NOT NULL);
                CREATE INDEX IF NOT EXISTS by_hour ON quotas(at);
                CREATE INDEX IF NOT EXISTS by_source ON quotas(action,source,at);
                CREATE INDEX IF NOT EXISTS by_address ON quotas(action,target,at);
            """)

    def close(self):
        self._pool.shutdown(wait=True)

    @contextmanager
    def tx(self):
        db = sqlite3.connect(self.db, timeout=4)
        db.row_factory = sqlite3.Row
        try:
            with db:
                db.execute("PRAGMA foreign_keys=ON")
                db.execute("BEGIN IMMEDIATE")
                yield db
        finally:
            db.close()

    def _tag(self, kind, text):
        return hmac.digest(self.key, (kind + ":" + text).encode(), "sha256")

    def _throttle(self, action, ip, dest):
        now = int(self.clock())
        source = self._tag("ip", ip)
        # Count by both origin and address so that changing one cannot reset the other.
        per_minute, per_hour, per_mail, global_minute, global_hour = {
            "send": (6, 30, 6, 12, 65),
            "code": (18, 100, 30, 80, 500),
            "login": (15, 120, 40, 90, 1000),
        }[action]
        with self.tx() as db:
            db.execute("DELETE FROM quotas WHERE at<=?", (now - 3600,))
            db.execute("DELETE FROM sessions WHERE expires<=?", (now,))
            rows = db.execute("SELECT source,target,at FROM quotas WHERE action=? AND at>?",
                              (action, now - 3600)).fetchall()
            here = [x["at"] for x in rows if x["source"] == source]
            same = [x["at"] for x in rows if x["target"] == dest]
            if action == "send" and same and now - max(same) < 60:
                raise Problem("slow", 429, 60 - now + max(same))
            if (len(rows) >= global_hour or len(here) >= per_hour or len(same) >= per_mail or
                    sum(t > now - 60 for t in here) >= per_minute or
                    sum(x["at"] > now - 60 for x in rows) >= global_minute):
                raise Problem("slow", 429, 60)
            db.execute("INSERT INTO quotas VALUES(?,?,?,?)", (action, source, dest, now))

    def _send(self, data, email, dest, ip):
        purpose = data.get("purpose")
        if purpose not in ("bind", "reset"):
            raise Problem("input")
        self._throttle("send", ip, dest)
        if not self._jobs.acquire(blocking=False):
            raise Problem("busy", 503)
        with self._pin_lock:
            now = int(self.clock())
            self._pins = {k: v for k, v in self._pins.items() if v.until > now}
            self._pins.pop((dest, purpose), None)
        try:
            self._dispatch(self._deliver, email, dest, purpose, "en" if data.get("lang") == "en" else "zh")
        except Exception:
            self._jobs.release()
            raise
        # Do not disclose whether this address has an account or was accepted for delivery.
        return {"retry": 60}

    def _deliver(self, email, dest, purpose, lang):
        slot = (dest, purpose)
        row = None
        try:
            with self.tx() as db:
                owner = db.execute("SELECT uid FROM users WHERE address_tag=?", (dest,)).fetchone()
            if (owner is not None) != (purpose == "reset"):
                return
            pin = f"{secrets.randbelow(1_000_000):06d}"
            row = Challenge(self._tag("code", pin), int(self.clock()) + FIVE_MINUTES,
                            owner["uid"] if owner else None)
            with self._pin_lock:
                self._pins[slot] = row
            self.sender(email, pin, purpose, lang)
        except Exception as exc:
            with self._pin_lock:
                if row is not None and self._pins.get(slot) is row:
                    self._pins.pop(slot, None)
            print("SMTP delivery failed:", type(exc).__name__, flush=True)
        finally:
            self._jobs.release()

    def _consume(self, dest, purpose, code):
        if not isinstance(code, str) or not re.fullmatch(r"[0-9]{6}", code):
            raise Problem("code")
        with self._pin_lock:
            slot = (dest, purpose)
            item = self._pins.get(slot)
            if not item or item.until <= self.clock():
                self._pins.pop(slot, None)
                raise Problem("code")
            item.attempts -= 1
            if not hmac.compare_digest(item.value, self._tag("code", code)):
                if not item.attempts:
                    del self._pins[slot]
                raise Problem("code")
            del self._pins[slot]
            return item.user

    @contextmanager
    def _capacity(self):
        if not self._hashing.acquire(timeout=2):
            raise Problem("busy", 503)
        try:
            yield
        finally:
            self._hashing.release()

    def _new_session(self, db, uid, data):
        now = int(self.clock())
        ttl = REMEMBER_DAYS * 86400 if data.get("remember") is True else SESSION_HOURS * 3600
        token = secrets.token_urlsafe(32)
        db.execute("""DELETE FROM sessions WHERE uid=? AND handle NOT IN (
                   SELECT handle FROM sessions WHERE uid=? ORDER BY created DESC, rowid DESC LIMIT 7)""",
                   (uid, uid))
        db.execute("INSERT INTO sessions VALUES(?,?,?,?)", (self._tag("session", token), uid, now, now+ttl))
        user = db.execute("SELECT hint,synced FROM users WHERE uid=?", (uid,)).fetchone()
        return {"session": token, "expires": now + ttl, **dict(user)}

    def _public(self, data, action, ip):
        address = email_of(data)
        dest = self._tag("email", address)
        if action == "send":
            return self._send(data, address, dest, ip)
        password = password_of(data)
        if action == "login":
            self._throttle("login", ip, dest)
            with self.tx() as db:
                row = db.execute("SELECT uid,salt,verifier FROM users WHERE address_tag=?", (dest,)).fetchone()
            with self._capacity():
                attempt = self.derive(password, row["salt"] if row else secrets.token_bytes(16))
            if row is None or not hmac.compare_digest(attempt, row["verifier"]):
                raise Problem("login", 401)
            with self.tx() as db:
                # If reset or deletion happened during derivation, don't revive the old session.
                if not db.execute("SELECT 1 FROM users WHERE uid=? AND verifier=?",
                                  (row["uid"], row["verifier"])).fetchone():
                    raise Problem("login", 401)
                return self._new_session(db, row["uid"], data)
        self._throttle("code", ip, dest)
        with self._capacity():
            uid = self._consume(dest, action, data.get("code"))
            salt = secrets.token_bytes(16)
            verifier = self.derive(password, salt)
        with self.tx() as db:
            if action == "bind":
                uid = secrets.token_hex(16)
                created = db.execute("""INSERT OR IGNORE INTO users(uid,address_tag,hint,salt,verifier,created)
                                     VALUES(?,?,?,?,?,?)""",
                                     (uid, dest, email_hint(address), salt, verifier, int(self.clock())))
                if not created.rowcount:
                    raise Problem("code")
                return self._new_session(db, uid, data)
            changed = db.execute("UPDATE users SET salt=?,verifier=? WHERE uid=? AND address_tag=?",
                                 (salt, verifier, uid, dest))
            if not changed.rowcount:
                raise Problem("code")
            db.execute("DELETE FROM sessions WHERE uid=?", (uid,))
            return {}

    def _active(self, db, handle):
        user = db.execute("""SELECT u.* FROM sessions s JOIN users u ON u.uid=s.uid
                          WHERE s.handle=? AND s.expires>?""", (handle, self.clock())).fetchone()
        if user is None:
            raise Problem("expired", 401)
        return user

    def _private(self, data, action, ip):
        token = data.get("session")
        if not isinstance(token, str) or not SESSION.fullmatch(token):
            raise Problem("expired", 401)
        handle = self._tag("session", token)
        with self.tx() as db:
            if action == "logout":
                db.execute("DELETE FROM sessions WHERE handle=?", (handle,))
                return {}
            row = self._active(db, handle)
            if action == "me":
                return {"hint": row["hint"], "synced": row["synced"]}
            if action == "sync":
                try:
                    merged = progress.merge(json.loads(row["records"]), data.get("records"))
                except (TypeError, ValueError, OverflowError):
                    raise Problem("records") from None
                stamp = int(self.clock())
                db.execute("UPDATE users SET records=?,synced=? WHERE uid=?",
                           (json.dumps(merged, allow_nan=False), stamp, row["uid"]))
                return {"records": merged, "synced": stamp}
        if action != "delete":
            raise Problem("input")
        password = password_of(data)
        self._throttle("login", ip, row["address_tag"])
        with self._capacity():
            if not hmac.compare_digest(self.derive(password, row["salt"]), row["verifier"]):
                raise Problem("login", 401)
        with self.tx() as db:
            current = self._active(db, handle)
            if current["verifier"] != row["verifier"]:
                raise Problem("expired", 401)
            db.execute("DELETE FROM users WHERE uid=?", (current["uid"],))
        with self._pin_lock:
            for purpose in ("reset", "bind"):
                self._pins.pop((row["address_tag"], purpose), None)
        return {}

    def request(self, data, ip):
        if not isinstance(data, dict):
            raise Problem("input")
        action = data.get("op")
        if not isinstance(action, str) or action not in ACTIONS:
            raise Problem("input")
        method = self._public if action in PUBLIC else self._private
        return {"ok": True, **method(data, action, ip)}


STATUS = {200: "OK", 400: "Bad Request", 401: "Unauthorized", 404: "Not Found", 405: "Method Not Allowed",
          413: "Content Too Large", 429: "Too Many Requests", 503: "Service Unavailable"}


def application(accounts):
    def app(env, start_response):
        code = 200
        try:
            path = env.get("PATH_INFO")
            if path == "/railweft/v1/status" and env["REQUEST_METHOD"] == "GET":
                result = {"ok": True, "service": "railweft", "protocol": 1}
            elif path != "/railweft/v1/account" or env.get("QUERY_STRING"):
                raise Problem("input", 404)
            elif env["REQUEST_METHOD"] != "POST":
                raise Problem("input", 405)
            else:
                size = int(env.get("CONTENT_LENGTH") or "0")
                if not 0 < size <= MAX_BODY:
                    raise Problem("input", 413)
                if env.get("CONTENT_TYPE", "").split(";")[0].lower() != "application/json":
                    raise Problem("input")
                payload = json.loads(env["wsgi.input"].read(size).decode("utf-8"))
                # This header is overwritten by the TLS reverse proxy, never passed from a client.
                ip = env.get("HTTP_X_REAL_IP") or env.get("REMOTE_ADDR", "local")
                result = accounts.request(payload, ip)
        except Problem as error:
            code = error.status
            result = {"ok": False, "error": error.kind, "retry": error.retry}
        except (ValueError, UnicodeError, OverflowError, RecursionError):
            code, result = 400, {"ok": False, "error": "input"}
        except Exception as exc:
            print("Account service:", type(exc).__name__, flush=True)
            code, result = 503, {"ok": False, "error": "busy"}
        raw = json.dumps(result, separators=(",", ":"), allow_nan=False).encode()
        start_response(f"{code} {STATUS[code]}", [
            ("Content-Type", "application/json"), ("Cache-Control", "no-store"),
            ("X-Content-Type-Options", "nosniff"), ("Content-Length", str(len(raw))),
        ])
        return [raw]
    return app


def serve(accounts, port):
    from waitress import serve as run
    run(application(accounts), host="127.0.0.1", port=port, threads=5, channel_timeout=15,
        max_request_header_size=8192, max_request_body_size=MAX_BODY + 1, connection_limit=48,
        expose_tracebacks=False, clear_untrusted_proxy_headers=True, ident="Railweft")


if __name__ == "__main__":
    import sys
    from delivery import Mailer
    os.umask(0o077)
    try:
        mail = Mailer()
        if sys.argv[1:] == ["--check-smtp"]:
            mail.check()
            print("Railweft SMTP login verified. No message sent.")
        else:
            serve(Accounts(Path(os.environ["STATE_DIRECTORY"]), mail), 17481)
    except Exception as exc:
        # Avoid printing SMTP responses or environment variables to journald.
        print("Account startup failed:", type(exc).__name__, flush=True)
        raise SystemExit(1) from None
