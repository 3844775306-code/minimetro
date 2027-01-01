"""One real Godot client and an isolated loopback timetable. No SMTP or live writes."""

import argparse
import os
import subprocess
import sys
import time
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Thread
from wsgiref.simple_server import WSGIRequestHandler, make_server

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "server/liveops"))
from dispatch import Timetable  # noqa: E402
from service import PUBLIC, player  # noqa: E402
from test_console import sample  # noqa: E402


class Quiet(WSGIRequestHandler):
    def log_message(self, *args):
        pass


def exercise(engine, tmp):
    store = Timetable(tmp / "timetable.db")
    feed = player(store)
    now = int(time.time())
    config = sample(now)
    config["percent"] = 100
    config["notice"]["title"] = "武汉三镇联运专线沿江快车临时改为周末服务运行时刻表"
    config["notice"]["body"] = "换乘枢纽至北站，双向通行。" * 25 + "终点站"
    count = 0

    def wrapper(env, start):
        nonlocal count
        assert env["PATH_INFO"] == PUBLIC and env["REQUEST_METHOD"] == "GET"
        assert not any(env.get(k) for k in ("QUERY_STRING", "HTTP_AUTHORIZATION", "HTTP_COOKIE", "CONTENT_LENGTH"))
        count += 1
        if count == 2:
            store.edit("save", {"serial": 0, "config": config}, now)
            store.edit("publish", {"serial": 1, "reason": "本机发布"}, now)
        if count == 3:
            store.edit("withdraw", {"serial": 2, "reason": "报名时撤回"}, now)
        if count == 4:
            store.edit("rollback", {"serial": 3, "reason": "还原赛程", "revision": 1}, now)
        return feed(env, start)

    with make_server("127.0.0.1", 0, wrapper, handler_class=Quiet) as server:
        worker = Thread(target=server.serve_forever, daemon=True)
        worker.start()
        env = os.environ.copy()
        for key in ("APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_CONFIG_HOME", "HOME"):
            env[key] = str(tmp)
        try:
            run = subprocess.run([engine, "--headless", "--path", str(ROOT), "--audio-driver", "Dummy",
                                  "--quit-after", "5400", "--max-fps", "90", "--script",
                                  "res://tests/run_board.gd", "--", str(server.server_port), str(tmp)],
                                 env=env, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=300)
            output = run.stdout + run.stderr
            print(output)
            if run.returncode or "DISPATCH FLOW PASSED" not in output or "ERROR:" in output or count != 5:
                raise SystemExit(f"Board flow failed ({count} loopback requests)")
        finally:
            server.shutdown()
            worker.join()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("godot")
    args = parser.parse_args()
    with TemporaryDirectory(prefix="railweft-board-") as folder:
        exercise(args.godot, Path(folder))
