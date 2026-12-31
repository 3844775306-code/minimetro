"""End-to-end verification with a local mailbox. No production addresses or credentials."""
import argparse
from io import BytesIO
import json
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from threading import Thread
import time
from wsgiref.simple_server import WSGIRequestHandler, make_server

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "server"))
from accounts import Accounts, application  # noqa: E402


class Quiet(WSGIRequestHandler):
    def log_message(self, *args):
        pass


def exercise(godot, scratch):
    def sink(email, pin, purpose, lang):
        if email not in {"rail-test@example.invalid", "rail-recover@example.invalid"}:
            raise ValueError("Only the reserved fixture is accepted")
        name = "lost" if email == "rail-recover@example.invalid" else purpose
        (scratch / (name + ".pin")).write_text(pin, encoding="ascii")

    offset = 0

    def clock():
        return int(time.time()) + offset

    service = Accounts(scratch / "data", sink, clock=clock, dispatch=lambda fn, *params: fn(*params))
    api = application(service)

    def wrapper(env, start_response):
        nonlocal offset
        # Advance the fixture between requests to test recovery without a minute-long sleep.
        had_session = (scratch / "bind.pin").exists()
        raw = env["wsgi.input"].read(int(env["CONTENT_LENGTH"]))
        env["wsgi.input"] = BytesIO(raw)
        request = json.loads(raw)
        if request["op"] == "bind" and request["email"] == "rail-recover@example.invalid":
            # Commit the account, then lose the response between the server and the game.
            response = api(env, lambda _status, _headers: None)
            if not json.loads(response[0]).get("ok"):
                raise AssertionError("Binding must have committed before the lost response")
            start_response("502 Bad Gateway", [("Content-Length", "0"), ("Cache-Control", "no-store")])
            return [b""]
        reply = api(env, start_response)
        if had_session:
            offset += 20
        return reply

    with make_server("127.0.0.1", 0, wrapper, handler_class=Quiet) as http:
        worker = Thread(target=http.serve_forever, daemon=True)
        worker.start()
        child_env = os.environ.copy()
        for k in ("APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_CONFIG_HOME"):
            child_env[k] = str(scratch)
        try:
            proc = subprocess.run([godot, "--headless", "--audio-driver", "Dummy", "--path", str(ROOT),
                                   "--quit-after", "4800", "--max-fps", "75", "--script", "res://tests/run_account.gd", "--",
                                   str(http.server_port), str(scratch)], env=child_env,
                                  encoding="utf-8", errors="replace", capture_output=True, timeout=220)
            output = proc.stdout + proc.stderr
            print(output)
            if (proc.returncode != 0 or "ACCOUNT FLOW PASSED" not in output or
                    "SCRIPT ERROR" in output or "ERROR:" in output):
                raise SystemExit(1)
            with service.tx() as db:
                for table in ("users", "sessions"):
                    if db.execute(f"SELECT count(*) FROM {table}").fetchone()[0]:
                        raise AssertionError("Account deletion did not clear records and sessions")
        finally:
            http.shutdown()
            worker.join()
            service.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("godot")
    args = parser.parse_args()
    with TemporaryDirectory(prefix="railweft-account-") as location:
        exercise(args.godot, Path(location))
