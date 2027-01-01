"""Short-lived, single-use sign-in. One browser session per authenticated SSH pipe."""

import json
import os
import re
import secrets
import select
import socket
import struct
import threading
import time
from pathlib import Path

from connect import OPERATOR
from dispatch import Problem

SIGN_IN = 120
SESSION = 7200
DENIED = "登录码无效、已使用或连接已关闭。请重新打开启动器。"


class Channel:
    def __init__(self, link, until):
        self.lock = threading.Lock()
        self.link = link
        self.until = until
        self.live = False
        self.link.settimeout(5)
        self.stream = link.makefile("rb")

    def close(self):
        self.stream.close()
        self.link.close()

    def disconnected(self):
        # The helper only speaks in response to a report request. While idle,
        # readability indicates EOF or a protocol violation.
        return self.link.fileno() < 0 or bool(select.select([self.link], [], [], 0)[0])

    def overview(self):
        with self.lock:
            try:
                self.link.sendall(b"report\n")
                line = self.stream.readline(32768)
                if line.endswith(b"\n"):
                    report = json.loads(line)
                    if isinstance(report, dict) and report.get("as_of"):
                        return report
                else:
                    self.close()
            except (ValueError, OSError):
                self.close()
            raise Problem("统计暂时不可用，可稍后刷新。发布功能仍可单独使用。", 503)


class Sessions:
    def __init__(self, clock=time.monotonic):
        self.clock = clock
        self.lock = threading.Lock()
        self.channels = {}
        self.failures = []

    def _prune(self):
        now = self.clock()
        for key, channel in list(self.channels.items()):
            if channel.lock.acquire(False):
                try:
                    if now >= channel.until or channel.disconnected():
                        self.channels.pop(key).close()
                finally:
                    channel.lock.release()

    def invite(self, link):
        with self.lock:
            self._prune()
            if len(self.channels) >= 16:
                link.close()
                return
            code = secrets.token_urlsafe(32)
            self.channels[code] = Channel(link, self.clock() + SIGN_IN)
            try:
                link.sendall((code + "\n").encode())
            except OSError:
                self.channels.pop(code).close()

    def login(self, code):
        with self.lock:
            self._prune()
            now = self.clock()
            self.failures = [at for at in self.failures if at > now - 30]
            if len(self.failures) >= 15:
                raise Problem("请等 30 秒再登录", 429)
            channel = self.channels.get(code) if isinstance(code, str) else None
            if not channel or channel.live:
                self.failures.append(now)
                raise Problem(DENIED, 401)
            self.channels.pop(code)
            token = secrets.token_urlsafe(32)
            channel.live = True
            channel.until = now + SESSION
            self.channels[token] = channel
            return {"token": token, "ttl": SESSION}

    def check(self, authorization, logout=False):
        with self.lock:
            self._prune()
            match = re.fullmatch(r"Bearer ([A-Za-z0-9_-]{43})", authorization)
            item = self.channels.get(match[1]) if match else None
            if not item or not item.live or self.clock() >= item.until:
                raise Problem("本次连接已结束，请重新打开启动器。", 401)
            if logout:
                with item.lock:
                    self.channels.pop(match[1]).close()
            return item

    def listen(self):
        path = Path(OPERATOR)
        if path.is_socket():
            path.unlink()
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as server:
            server.bind(OPERATOR)
            os.chmod(OPERATOR, 0o600)
            server.listen(4)
            server.settimeout(2)
            while True:
                try:
                    conn, _ = server.accept()
                except TimeoutError:
                    with self.lock:
                        self._prune()
                    continue
                peer = conn.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, struct.calcsize("3i"))
                if struct.unpack("3i", peer)[1] == 0:
                    self.invite(conn)
                else:
                    conn.close()
