"""Independent Waitress applications. Only the player listener has an nginx route."""

import json
import os
import re
import sqlite3
import threading
import time
from http import HTTPStatus
from pathlib import Path

from access import Sessions
from dispatch import Problem, Timetable, encode, fields, require

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
ASSETS = {
    "/": (HERE / "admin/index.html", "text/html; charset=utf-8"),
    "/console.js": (HERE / "admin/console.js", "text/javascript; charset=utf-8"),
    "/console.css": (HERE / "admin/console.css", "text/css; charset=utf-8"),
    "/brand.svg": (ROOT / "art/railweft.svg", "image/svg+xml"),
    "/day.webp": (ROOT / "web/day.webp", "image/webp"),
    "/night.webp": (ROOT / "web/night.webp", "image/webp"),
    "/latin.woff2": (ROOT / "web/RailweftLatin.woff2", "font/woff2"),
}
SECURITY = [
    ("Cache-Control", "no-store"), ("X-Content-Type-Options", "nosniff"),
    ("Referrer-Policy", "no-referrer"), ("X-Frame-Options", "DENY"),
    ("Cross-Origin-Resource-Policy", "same-origin"),
    ("Permissions-Policy", "camera=(), microphone=(), geolocation=()"),
    ("Content-Security-Policy", "default-src 'none'; script-src 'self'; style-src 'self'; "
     "img-src 'self'; font-src 'self'; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'; "
     "form-action 'none'; object-src 'none'"),
]
PUBLIC = "/railweft/v1/dispatch"
JSON = "application/json; charset=utf-8"


def parse(env):
    require(env.get("CONTENT_TYPE", "").lower().split(";")[0] == "application/json")
    length = env.get("CONTENT_LENGTH", "")
    require(length.isdigit() and 0 < int(length) <= 16384)
    try:
        data = json.loads(env["wsgi.input"].read(int(length)).decode("utf-8"))
    except (ValueError, RecursionError):
        raise Problem("无法读取请求")
    require(isinstance(data, dict))
    return data


def application(handler):
    def wsgi(env, start):
        mime = JSON
        try:
            if env.get("REMOTE_ADDR") != "127.0.0.1" or env.get("QUERY_STRING"):
                raise Problem("无此地址", 404)
            reply = handler(env)
            if isinstance(reply, tuple):
                content, mime = reply
            else:
                content = encode(reply).encode()
            status = 200
        except Problem as e:
            status = e.status
            content = encode({"error": str(e)}).encode()
        except (OSError, sqlite3.Error):
            status = 503
            content = b'{"error":"unavailable"}'
        start(f"{status} {HTTPStatus(status).phrase}",
              SECURITY + [("Content-Type", mime), ("Content-Length", str(len(content)))])
        return [content]
    return wsgi


def player(store):
    @application
    def get(env):
        if env.get("PATH_INFO") != PUBLIC:
            raise Problem("无此地址", 404)
        if env.get("REQUEST_METHOD") != "GET":
            raise Problem("只允许读取", 405)
        return store.public(int(time.time()))
    return get


def console(store, sessions):
    @application
    def route(env):
        host = env.get("HTTP_HOST", "")
        if not re.fullmatch(r"127\.0\.0\.1:[1-9][0-9]{0,4}", host):
            raise Problem("请使用本机启动器", 403)
        path, method = env["PATH_INFO"], env["REQUEST_METHOD"]
        if method == "GET" and path in ASSETS:
            file, mime = ASSETS[path]
            return file.read_bytes(), mime
        if method != "POST" or not path.startswith("/api/"):
            raise Problem("无此地址", 404)
        if env.get("HTTP_ORIGIN") != "http://" + host:
            raise Problem("只接受本机同源请求", 403)
        op = path[5:]
        if op == "login":
            data = parse(env)
            fields(data, "code")
            return sessions.login(data["code"])
        who = sessions.check(env.get("HTTP_AUTHORIZATION", ""), logout=op == "logout")
        data = parse(env)
        now = int(time.time())
        if op in ("logout", "state", "overview"):
            fields(data, "")
            if op == "logout":
                return {"ok": True}
            return who.overview() if op == "overview" else store.read(now)
        if op == "history":
            fields(data, "before")
            return store.history(data["before"])
        if op in ("save", "discard", "publish", "withdraw", "rollback"):
            return store.edit(op, data, now)
        raise Problem("未知操作", 404)
    return route


def listener(app, port, workers):
    from waitress.server import create_server
    return create_server(app, map={}, host="127.0.0.1", port=port, threads=workers,
                         max_request_header_size=8192, max_request_body_size=16385, channel_timeout=20,
                         expose_tracebacks=False, clear_untrusted_proxy_headers=True, ident="Railweft")


def main():
    state = Path(os.environ["STATE_DIRECTORY"])
    store, sessions = Timetable(state / "dispatch.db"), Sessions()
    admin = listener(console(store, sessions), 17482, 4)
    public = listener(player(store), 17483, 3)
    workers = [threading.Thread(target=fn, daemon=True) for fn in (sessions.listen, admin.run, public.run)]
    for worker in workers:
        worker.start()
    while all(t.is_alive() for t in workers):
        time.sleep(1)
    raise SystemExit(1)


if __name__ == "__main__":
    main()
