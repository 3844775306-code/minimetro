"""No external network or real mailboxes. Run `python -B -m unittest discover -s server`."""

from concurrent.futures import ThreadPoolExecutor
from io import BytesIO
import json
from pathlib import Path
import tempfile
import unittest

from accounts import Accounts, Problem, application, password_hash
from delivery import build_message
from progress import merge


class AccountTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.clock = 1_900_000_000
        self.inbox = {}
        self.address = "test+one@example.invalid"
        self.password = "test-ONLY-passphrase"
        self.ip = "127.0.0.1"
        self.restart()

    def restart(self, slow=False):
        if hasattr(self, "service"):
            self.service.close()
        # Production derivation is covered once below. Other tests focus on transitions.
        self.service = Accounts(Path(self.temp.name), self.deliver, clock=lambda: self.clock,
                                dispatch=lambda f, *args: f(*args),
                                derive=password_hash if slow else lambda pw, salt: pw[::-1] + salt)
        self.addCleanup(self.service.close)

    def deliver(self, address, code, purpose, lang):
        self.inbox[(address, purpose)] = code

    def ask(self, op, **params):
        data = dict(op=op, email=self.address, password=self.password)
        data.update(params)
        return self.service.request(data, self.ip)

    def reject(self, kind, op, **params):
        with self.assertRaises(Problem) as error:
            self.ask(op, **params)
        self.assertEqual(error.exception.kind, kind)

    def code(self, purpose="bind"):
        self.ask("send", purpose=purpose)
        return self.inbox[self.address, purpose]

    def bind(self):
        return self.ask("bind", code=self.code())["session"]

    def test_scrypt_restart_and_no_plain_credentials(self):
        self.restart(slow=True)
        first = self.bind()
        self.restart(slow=True)
        self.assertTrue(self.ask("me", session=first)["ok"])
        second = self.ask("login", email="  TEST+ONE@example.invalid  ", remember=True)
        self.assertEqual(second["expires"], self.clock + 30 * 86400)
        self.assertNotIn(self.address, second["hint"])
        raw = (Path(self.temp.name) / "accounts.db").read_bytes()
        for item in (self.address, first, self.password, second["session"]):
            self.assertNotIn(item.encode(), raw)

    def test_purpose_owner_replay_and_expiry(self):
        pin = self.code()
        self.reject("code", "reset", code=pin)
        self.reject("code", "bind", email="other@example.invalid", code=pin)
        self.reject("password", "bind", code=pin, password="short")
        self.ask("bind", code=pin)
        self.reject("code", "bind", code=pin)
        self.clock += 60
        reset = self.code("reset")
        self.clock += 300
        self.reject("code", "reset", code=reset)

    def test_resend_and_attempt_limit(self):
        old = self.code()
        self.clock += 59
        self.reject("slow", "send", purpose="reset")
        self.clock += 1
        current = self.code()
        if old != current:
            self.reject("code", "bind", code=old)
        wrong = "000000" if current != "000000" else "999999"
        for _ in range(5):
            self.reject("code", "bind", code=wrong)
        self.reject("code", "bind", code=current)
        self.restart()
        self.reject("slow", "send", purpose="bind")

    def test_ip_and_address_quota(self):
        for i in range(6):
            self.ask("send", email=f"t{i}@example.invalid", purpose="bind")
        self.reject("slow", "send", purpose="bind")
        for i in range(6):
            self.clock += 60
            self.ip = "192.0.2." + str(i)
            self.ask("send", purpose="bind")
        self.clock += 60
        self.reject("slow", "send", purpose="bind")
        self.clock += 3600
        self.bind()

    def test_fail_closed_and_reset_privacy(self):
        neutral = self.ask("send", purpose="reset")
        self.assertEqual(len(self.inbox), 0)
        self.clock += 60
        original = self.bind()
        self.clock += 60
        self.assertEqual(neutral, self.ask("send", purpose="bind"))
        self.assertTrue(self.ask("me", session=original)["ok"])
        self.clock += 60
        self.assertEqual(neutral, self.ask("send", purpose="reset"))
        self.assertIn((self.address, "reset"), self.inbox)
        self.reject("login", "login", password="this is wrong")
        self.reject("login", "login", email="missing@example.invalid")

    def test_delivery_error_revokes_pin(self):
        def fail(*args):
            self.deliver(*args)
            raise OSError("simulated delivery issue")
        self.service.sender = fail
        self.reject("code", "bind", code=self.code())

    def test_reset_revokes_all_sessions_and_preserves_progress(self):
        first, second = self.bind(), self.ask("login")["session"]
        record = {"puzzle_stars": {"rush": 2}}
        self.ask("sync", session=first, records=record)
        self.clock += 60
        pin = self.code("reset")
        self.ask("reset", code=pin, password="second-only-password")
        self.reject("code", "reset", code=pin)
        for token in (first, second):
            self.reject("expired", "me", session=token)
        self.reject("login", "login")
        token = self.ask("login", password="second-only-password")["session"]
        self.assertEqual(self.ask("sync", session=token, records={})["records"], record)

    def test_parallel_confirmation_only_one_success(self):
        pin = self.code()
        def attempt(_):
            try:
                self.ask("bind", code=pin)
                return True
            except Problem as error:
                self.assertEqual(error.kind, "code")
                return False
        with ThreadPoolExecutor(4) as pool:
            self.assertEqual(sum(pool.map(attempt, range(4))), 1)

    def test_parallel_merge_and_account_isolation(self):
        first, second = self.bind(), self.ask("login")["session"]
        with ThreadPoolExecutor(2) as pool:
            tasks = [pool.submit(self.ask, "sync", session=session, records=records)
                     for session, records in (
                         (first, {"best": {"classic": 100}, "puzzle_best": {"rush": 12.5}}),
                         (second, {"best": {"classic": 2}, "puzzle_best": {"rush": 42.0},
                                   "campaigns": {"wuhan": 3}}))]
            for task in tasks:
                self.assertTrue(task.result()["ok"])
        expected = {"best": {"classic": 100}, "puzzle_best": {"rush": 12.5}, "campaigns": {"wuhan": 3}}
        self.assertEqual(self.ask("sync", session=first, records={})["records"], expected)
        self.address = "two@example.invalid"
        other = self.bind()
        self.assertEqual(self.ask("sync", session=other, records={})["records"], {})
        self.ask("logout", session=first)
        self.reject("expired", "me", session=first)
        self.assertTrue(self.ask("me", session=second)["ok"])
        self.reject("login", "delete", session=second, password="this is wrong")
        self.ask("delete", session=second)
        self.reject("expired", "me", session=second)
        self.assertTrue(self.ask("me", session=other)["ok"])
        self.clock += 12 * 3600
        self.reject("expired", "me", session=other)

    def test_input_safety_and_anonymous_calls(self):
        for email in ("a\r\nBcc:x@example.invalid", ".name@test.net", "who@#domain.cn",
                      "a.@a.net", "a..b@host.com", "名字@example.invalid", "hello@a..io"):
            self.reject("email", "send", purpose="bind", email=email)
        for op in ("sync", "me", "logout", "delete"):
            self.reject("expired", op)
        for value in ([], {"honors": {"first": True}}, {"campaigns": {"wuhan": 4}},
                      {"best": {"classic": float("inf")}}, {"profile": {}}, {"map_best": {"custom": 1}},
                      {"puzzle_stars": {"rush": 2.5}}, {"puzzle_best": {"rush": -1}}):
            with self.assertRaises(ValueError):
                merge({}, value)

    def test_mail_template(self):
        for lang in ("zh", "en"):
            msg = build_message(self.address, "000031", "bind", lang)
            self.assertIn("Railweft", msg["Subject"])
            self.assertIn("000031", msg.get_body(("plain",)).get_content())
            self.assertIn("000031", msg.get_body(("html",)).get_content())

    def test_http_contract(self):
        app = application(self.service)
        def round_trip(body=b"{}", **kw):
            env = dict(REQUEST_METHOD="POST", PATH_INFO="/railweft/v1/account", CONTENT_TYPE="application/json",
                       CONTENT_LENGTH=str(len(body)))
            env["wsgi.input"] = BytesIO(body)
            env.update(kw)
            status = []
            out = app(env, lambda s, hdrs: status.append((s, dict(hdrs))))
            self.assertEqual(status[0][1]["Cache-Control"], "no-store")
            return int(status[0][0][:3]), json.loads(out[0])
        self.assertEqual(round_trip(REQUEST_METHOD="GET")[0], 405)
        self.assertEqual(round_trip(b"x"*25000)[0], 413)
        self.assertEqual(round_trip(b"bad")[0], 400)
        self.assertEqual(round_trip(CONTENT_TYPE="text/plain")[0], 400)
        self.assertEqual(round_trip(QUERY_STRING="password=x")[0], 404)
        self.assertEqual(round_trip(b'{"op":"me"}')[0], 401)
        self.assertEqual(round_trip(PATH_INFO="/railweft/v1/status", REQUEST_METHOD="GET")[0], 200)
