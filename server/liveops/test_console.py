"""Run from server/liveops. No network, production state or SMTP required."""

import io
import json
import socket
import sqlite3
import tempfile
import threading
import unittest
from concurrent.futures import ThreadPoolExecutor
from copy import deepcopy
from pathlib import Path

from access import Sessions
from connect import report
from dispatch import DAY, EMPTY, Problem, Timetable, public_view, validate
from service import PUBLIC, console, player

NOW = 1800000000
HOST = "127.0.0.1:24720"


def sample(now=NOW):
    window = {"starts": now - 60, "ends": now + 3600, "title": "武汉 · 三镇联运", "title_en": "River link"}
    return {**deepcopy(EMPTY), "percent": 60, "platforms": ["windows", "web"],
            "notice": {**window, "tone": "update", "body": "班次调整\n从汉口出发。", "body_en": "A new schedule."},
            "event": {**window, "seed": 789, "target": 30, "city": "wuhan", "bonus": "train", "seconds": 180}}


def request(app, path, body=None, bearer="", method="POST", **extra):
    b = json.dumps(body or {}).encode()
    env = {"PATH_INFO": path, "REMOTE_ADDR": "127.0.0.1", "REQUEST_METHOD": method,
           "HTTP_HOST": HOST, "HTTP_ORIGIN": "http://" + HOST, "HTTP_AUTHORIZATION": bearer,
           "CONTENT_TYPE": "application/json", "CONTENT_LENGTH": str(len(b)), "wsgi.input": io.BytesIO(b), **extra}
    result = []
    output = b"".join(app(env, lambda code, headers: result.extend((int(code.split()[0]), dict(headers)))))
    return result[0], json.loads(output) if result[1]["Content-Type"].startswith("application/json") else output


class BoardTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / "dispatch.db"
        self.store = Timetable(self.path)
        self.blank = {"schema": 1, "now": NOW, "notice": None, "event": None}

    def save(self, serial=0, config=None):
        return self.store.edit("save", {"serial": serial, "config": config or sample()}, NOW)

    def publish(self, serial=1):
        return self.store.edit("publish", {"serial": serial, "reason": "测试说明"}, NOW)

    def test_private_draft_persistence_and_discard(self):
        self.assertEqual(self.store.public(NOW), self.blank)
        self.assertEqual(self.save()["draft"], sample())
        self.assertEqual(Timetable(self.path).read(NOW)["draft"], sample())
        self.assertEqual(self.store.public(NOW), self.blank)
        self.assertIsNone(self.store.edit("discard", {"serial": 1}, NOW)["draft"])
        with self.assertRaises(Problem):
            self.publish(2)
        self.assertEqual(self.store.read(NOW)["serial"], 2)

    def test_schedule_and_no_private_fields(self):
        cfg = sample()
        cfg["notice"]["starts"] = NOW + 100
        self.save(config=cfg)
        saved = self.publish()
        self.assertIsNone(saved["draft"])
        self.assertEqual(self.store.public(NOW - 61)["event"], None)
        feed = self.store.public(NOW)
        self.assertEqual(set(feed), set(self.blank) | {"platforms", "percent", "min_version"})
        self.assertIsNone(feed["notice"])
        self.assertNotIn("班次", str(feed))
        self.assertEqual(self.store.public(NOW + 100)["notice"], cfg["notice"])
        self.assertEqual(self.store.public(NOW + 3600), {**self.blank, "now": NOW + 3600})

    def test_each_challenge_rule_affects_record(self):
        cfg = sample()
        identity = public_view(cfg, NOW)["event"]["id"]
        cfg["event"]["title"] = "校正文字"
        self.assertEqual(identity, public_view(cfg, NOW)["event"]["id"])
        for field, new in dict(city="london", starts=NOW, target=18, seconds=480,
                               seed=555, bonus="crossings").items():
            another = deepcopy(cfg)
            another["event"][field] = new
            self.assertNotEqual(identity, public_view(another, NOW)["event"]["id"])

    def test_withdraw_and_rollback_make_new_editions(self):
        self.save()
        self.publish()
        self.save(2, {**sample(), "percent": 80})
        self.store.edit("withdraw", {"serial": 3, "reason": "临时撤下"}, NOW)
        self.assertEqual(self.store.public(NOW), self.blank)
        new = self.store.edit("rollback", {"serial": 4, "reason": "恢复一版", "revision": 1}, NOW)
        self.assertEqual((new["revision"], new["live"], new["draft"]["percent"]), (3, sample(), 80))
        history = self.store.history(4)["entries"]
        self.assertEqual(history[0]["source"], 1)
        self.assertEqual([x["action"] for x in history], ["rollback", "withdraw", "publish", "initial"])
        self.assertEqual(self.store.history(1)["entries"], history[-1:])

    def test_atomic_conflict(self):
        def edit(i):
            try:
                return self.save(0, {**sample(), "percent": 10 + i})["serial"]
            except Problem as e:
                return e.status
        with ThreadPoolExecutor(max_workers=6) as pool:
            codes = list(pool.map(edit, range(8)))
        self.assertEqual(codes.count(1), 1)
        self.assertEqual(codes.count(409), 7)
        with self.assertRaises(Problem):
            self.publish(0)

    def test_limits_and_expiration(self):
        for key, value in [("platforms", []), ("platforms", ["android", "android"]), ("percent", True),
                           ("percent", 101), ("min_version", "1.1.9"), ("min_version", "1.2.0-rc"),
                           ("event.city", "custom"), ("event.seed", -3), ("event.seconds", 12.5),
                           ("event.bonus", "coins"), ("event.target", 61), ("event.ends", NOW - DAY),
                           ("notice.tone", "billing"), ("notice.title", "a\u202eb"), ("notice.body", "<b>"),
                           ("notice.title_en", ""), ("notice.body", "a" * 361), ("notice.script", "test"),
                           ("event.starts", NOW - 93 * DAY), ("unknown", None)]:
            cfg = sample()
            sub, _, field = key.rpartition(".")
            (cfg[sub] if sub else cfg)[field] = value
            with self.subTest(key=key), self.assertRaises(Problem):
                validate(cfg)
        self.save(config=sample(NOW - 3601))
        with self.assertRaises(Problem):
            self.publish()
        self.assertEqual(self.store.read(NOW)["revision"], 0)

    def test_reports_are_aggregate_only(self):
        path = self.path.parent / "test.db"
        db = sqlite3.connect(path)
        self.addCleanup(db.close)
        db.executescript("""
            CREATE TABLE users (created INTEGER,synced INTEGER,records TEXT,hint TEXT);
            CREATE TABLE sessions(expires INTEGER);
            CREATE TABLE quotas(action TEXT,at INTEGER);
        """)
        for i in range(4):
            progress = {"map_best": {"classic|wuhan": 333, "manager|wuhan": 222}, "campaigns": {"wuhan": 2},
                        "puzzle_stars": {"orbit": 3}, "puzzle_best": {"orbit": 2 + i},
                        "legacy_puzzle_stars": {"tide": 1}}
            db.execute("INSERT INTO users VALUES (?,?,?,?)",
                       (NOW - i*DAY, NOW, json.dumps(progress), "not-a-field.invalid"))
        db.executemany("INSERT INTO sessions VALUES (?)", [(NOW,), (NOW+1,)])
        db.executemany("INSERT INTO quotas VALUES ('send', ?)", [(NOW-100,), (NOW-3600,)])
        db.commit()
        snap = report(path.as_uri() + "?mode=ro", NOW)
        self.assertEqual((snap["accounts"], snap["sessions"], snap["hour"]["send"]), (4, 1, 1))
        self.assertEqual(snap["cities"]["wuhan"], {"played": 4, "cleared": 4, "stars": [0, 4, 0]})
        self.assertEqual(snap["puzzles"]["orbit"]["median"], 3.5)
        self.assertEqual(snap["puzzles"]["tide"]["cleared"], 0)
        self.assertNotIn("not-a-field", str(snap))
        self.assertNotIn("333", str(snap))
        self.assertEqual(snap["days"][-1]["bound"], 1)
        self.assertEqual(sum(row["synced"] for row in snap["hours"]), 4)


class ApiTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.store = Timetable(Path(folder.name) / "local.db")
        self.now = 0
        self.sessions = Sessions(lambda: self.now)
        self.console = console(self.store, self.sessions)
        self.feed = player(self.store)
        self.a, self.b = socket.socketpair()
        self.addCleanup(self.cleanup)
        self.sessions.invite(self.a)
        self.code = self.b.recv(64).strip().decode()

    def cleanup(self):
        for channel in self.sessions.channels.values():
            channel.close()
        self.b.close()
        self.a.close()

    def call(self, name, *args, **kwargs):
        return request(self.console, "/api/" + name, *args, **kwargs)

    def login(self):
        status, result = self.call("login", {"code": self.code})
        self.assertEqual(status, 200)
        return "Bearer " + result["token"]

    def test_public_listener_cannot_route_to_console(self):
        for path in ("/", "/console.js", "/api/overview", "/api/state", "/api/login", "/api/publish"):
            for method in ("GET", "POST"):
                self.assertEqual(request(self.feed, path, method=method)[0], 404)
        self.assertEqual(request(self.feed, PUBLIC, method="GET")[0], 200)
        self.assertEqual(request(self.feed, PUBLIC)[0], 405)
        self.assertEqual(request(self.feed, PUBLIC, method="GET", QUERY_STRING="draft=1")[0], 404)
        self.assertEqual(request(self.console, PUBLIC, method="GET")[0], 404)

    def test_one_use_and_logout(self):
        token = self.login()
        self.assertEqual(self.call("login", {"code": self.code})[0], 401)
        self.assertEqual(self.call("state", bearer="Bearer " + self.code)[0], 401)
        self.assertEqual(self.call("state", bearer=token)[0], 200)
        self.assertEqual(self.call("logout", bearer=token)[0], 200)
        self.assertEqual(self.call("state", bearer=token)[0], 401)

    def test_clock(self):
        self.now = 120
        self.assertEqual(self.call("login", {"code": self.code})[0], 401)

    def test_timeout(self):
        token = self.login()
        self.now += 7200
        self.assertEqual(self.call("state", bearer=token)[0], 401)

    def test_disconnect_and_report(self):
        token = self.login()
        def fake():
            if self.b.recv(7) == b"report\n":
                self.b.sendall(b'{"as_of":1,"accounts":42}\n')
        t = threading.Thread(target=fake)
        t.start()
        self.assertEqual(self.call("overview", bearer=token)[1]["accounts"], 42)
        t.join(2)
        self.b.close()
        self.assertEqual(self.call("state", bearer=token)[0], 401)

    def test_reject_wrong_origin_and_no_session(self):
        for op in ("save", "publish", "rollback", "withdraw", "discard", "state", "history", "overview"):
            self.assertEqual(self.call(op)[0], 401)
        for extra, code in [({"HTTP_ORIGIN": "http://localhost"}, 403), ({"HTTP_HOST": "example.invalid"}, 403),
                            ({"QUERY_STRING": "x=1"}, 404), ({"REMOTE_ADDR": "192.0.2.10"}, 404),
                            ({"CONTENT_TYPE": "text/plain"}, 400), ({"CONTENT_LENGTH": "24000"}, 400)]:
            self.assertEqual(self.call("login", {"code": self.code}, **extra)[0], code)
        self.login()


if __name__ == "__main__":
    unittest.main()
