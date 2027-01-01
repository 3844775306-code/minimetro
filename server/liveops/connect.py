"""Fixed command run by the SSH launcher's pipe. No parameters or remote SQL.

Only a one-use sign-in code goes to the launching process. The private service has
no filesystem permissions on the account DB. Its local socket accepts a fixed
aggregate snapshot from this helper, never individual account data.
"""

import json
import os
import re
import select
import socket
import sqlite3
import statistics
import sys
import time
from contextlib import closing

from dispatch import CITIES

PUZZLES = "crossing orbit handover lean rush junction ridge reserve relay tide strait twins".split()
ACCOUNT_DB = "file:/var/lib/railweft/accounts.db?mode=ro"
OPERATOR = "/run/railweft-ops/operator.sock"
DAY = 86400


def report(path=ACCOUNT_DB, now=None):
    now = int(time.time()) if now is None else now
    today = (now + 28800) // DAY * DAY - 28800
    days = [{"date": today - n * DAY, "bound": 0, "synced": 0} for n in reversed(range(30))]
    hours = [{"date": today + n * 3600, "bound": 0, "synced": 0} for n in range(24)]
    cities = {key: {"played": 0, "cleared": 0, "stars": [0, 0, 0]} for key in CITIES}
    puzzles = {key: {"cleared": 0, "stars": [0, 0, 0]} for key in PUZZLES}
    times = {key: [] for key in PUZZLES}
    total = synced = with_records = 0
    requests = {"login": 0, "send": 0, "code": 0}
    with closing(sqlite3.connect(path, timeout=1, uri=True)) as db:
        db.execute("PRAGMA query_only=ON")
        db.execute("PRAGMA trusted_schema=OFF")
        db.execute("BEGIN")
        sessions = db.execute("SELECT count(*) FROM sessions WHERE expires>?", (now,)).fetchone()[0]
        for kind, count in db.execute("SELECT action,count(*) FROM quotas WHERE at>? GROUP BY action", (now-3600,)):
            if kind in requests:
                requests[kind] = count
        for created, last, raw in db.execute("SELECT created,synced,records FROM users"):
            total += 1
            synced += int(last > 0)
            for field, stamp in (("bound", created), ("synced", last)):
                if days[0]["date"] <= stamp <= now:
                    days[(stamp - days[0]["date"]) // DAY][field] += 1
                    if stamp >= today:
                        hours[(stamp - today) // 3600][field] += 1
            records = json.loads(raw)
            if not any(records.values()):
                continue
            with_records += 1
            played = {key.partition("|")[2] for key in records.get("map_best", {})}
            for key in played & cities.keys():
                cities[key]["played"] += 1
            for field, rows in (("campaigns", cities), ("puzzle_stars", puzzles)):
                for key, star in records.get(field, {}).items():
                    if key in rows and type(star) is int and 1 <= star <= 3:
                        rows[key]["cleared"] += 1
                        rows[key]["stars"][star - 1] += 1
            for key, seconds in records.get("puzzle_best", {}).items():
                if key in times and type(seconds) in (int, float) and 0 < seconds <= 31536000:
                    times[key].append(seconds)
    for key, values in times.items():
        puzzles[key]["median"] = round(statistics.median(values), 1) if len(values) >= 3 else None
    return {"as_of": now, "accounts": total, "synced": synced, "progress": with_records,
            "sessions": sessions, "hour": requests, "days": days, "hours": hours,
            "cities": cities, "puzzles": puzzles}


def connect():
    if sys.stdout.isatty() or not os.environ.get("SSH_CONNECTION") or len(sys.argv) != 1:
        return 1
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as link:
        link.settimeout(5)
        link.connect(OPERATOR)
        with link.makefile("rb", buffering=0) as reader:
            invitation = reader.readline(60)
            if not re.fullmatch(rb"[A-Za-z0-9_-]{43}\n", invitation):
                return 1
            sys.stdout.buffer.write(invitation)
            sys.stdout.buffer.flush()
            valid_until = time.monotonic() + 7350
            cached = b"{}\n"
            refreshed = 0
            while time.monotonic() < valid_until:
                ready = select.select([link, sys.stdin], [], [], 10)[0]
                if sys.stdin in ready:
                    break
                if link not in ready:
                    continue
                if reader.readline(10) != b"report\n":
                    break
                if time.monotonic() >= refreshed:
                    try:
                        cached = json.dumps(report(), separators=(",", ":"), allow_nan=False).encode() + b"\n"
                    except (OSError, sqlite3.Error, ValueError, TypeError, KeyError):
                        cached = b"{}\n"
                    refreshed = time.monotonic() + 15
                link.sendall(cached)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(connect())
    except OSError:
        raise SystemExit(1)
