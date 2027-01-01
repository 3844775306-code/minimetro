"""A single editable timetable, a linear revision log and a read-only player view."""

import hashlib
import json
import re
import sqlite3
import unicodedata
from contextlib import closing, contextmanager

CITIES = "paper london paris newyork berlin tokyo shanghai chongqing hongkong wuhan guangzhou beijing".split()
PLATFORMS = ["windows", "android", "web"]
LIMITS = {180: 60, 300: 110, 480: 210}
EMPTY = {"notice": None, "event": None, "platforms": PLATFORMS, "percent": 100, "min_version": "1.2.0"}
DAY = 86400


class Problem(Exception):
    def __init__(self, message="请求格式不正确", status=400):
        super().__init__(message)
        self.status = status


def require(ok, message="请求格式不正确"):
    if not ok:
        raise Problem(message)


def fields(obj, keys):
    require(isinstance(obj, dict) and obj.keys() == set(keys.split()), "字段缺失或存在未知设置")


def number(value, low, high, message):
    require(type(value) is int and low <= value <= high, message)


def plain(value, minimum, maximum, name, lines=1):
    require(isinstance(value, str) and minimum <= len(value) <= maximum and value.strip() == value,
            f"{name}需要 {minimum}–{maximum} 个字符，首尾不留空白")
    require(value.count("\n") < lines and all(
        char == "\n" or (unicodedata.category(char)[0] not in "CZ" or char == " ")
        for char in value), f"{name}最多 {lines} 行，不能有隐藏控制字符")
    require("<" not in value and ">" not in value, f"{name}只支持纯文本，请移除尖括号")


def validate(config):
    fields(config, "notice event platforms percent min_version")
    targets = config["platforms"]
    require(isinstance(targets, list) and 1 <= len(targets) <= 3
            and all(x in PLATFORMS for x in targets) and len(set(targets)) == len(targets), "至少选择一个客户端")
    number(config["percent"], 1, 100, "投放比例为 1–100 的整数")
    version = config["min_version"]
    require(isinstance(version, str) and re.fullmatch(r"[1-9]\d{0,2}(?:\.(?:0|[1-9]\d{0,2})){2}", version, re.ASCII)
            and tuple(map(int, version.split("."))) >= (1, 2, 0), "最低版本格式为 1.2.0，不能低于 1.2.0")
    for key, label in (("notice", "公告"), ("event", "活动")):
        item = config[key]
        if item is None:
            continue
        extra = "body body_en tone" if key == "notice" else "city seed bonus seconds target"
        fields(item, "starts ends title title_en " + extra)
        for k in ("starts", "ends"):
            number(item[k], 1735689600, 4102444800, f"请检查{label}起止时间")
        require(60 <= item["ends"] - item["starts"] <= 90 * DAY, f"{label}时长需在 1 分钟至 90 天之间")
        plain(item["title"], 1, 26, label + "标题")
        plain(item["title_en"], 0, 48, label + "英文标题")
        if key == "notice":
            plain(item["body"], 1, 360, "公告正文", 8)
            plain(item["body_en"], 0, 720, "英文正文", 12)
            require(bool(item["title_en"]) == bool(item["body_en"]), "填写英文版时，请同时填写标题与正文")
            require(item["tone"] in ("news", "update", "service"), "请检查公告类别")
        else:
            require(item["city"] in CITIES, "请选择内置城市")
            require(item["bonus"] in ("standard", "train", "crossings", "carriage"), "未知补给方案")
            number(item["seed"], 1, 999999999, "地图种子需为 1–999999999 的整数")
            require(type(item["seconds"]) is int and item["seconds"] in LIMITS, "挑战时长可选 3、5 或 8 分钟")
            limit = LIMITS[item["seconds"]]
            number(item["target"], 5, limit, f"请将本档目标设为 5–{limit} 人")


def encode(value):
    return json.dumps(value, separators=(",", ":"), ensure_ascii=False, sort_keys=True)


def public_view(config, now):
    """Filter *before* serialization. Unpublished and future text never crosses this boundary."""
    result = {"schema": 1, "now": now, "notice": None, "event": None}
    for key in ("notice", "event"):
        item = config[key]
        if item and item["starts"] <= now < item["ends"]:
            result[key] = dict(item)
            if key == "event":
                # Fixing a typo does not reset best scores. Changing a rule does.
                rules = [item[k] for k in ("starts", "city", "seed", "bonus", "seconds", "target")]
                result[key]["id"] = hashlib.sha256(encode(rules).encode()).hexdigest()[:24]
            for field in ("platforms", "percent", "min_version"):
                result[field] = config[field]
    return result


class Timetable:
    """One SQLite transaction per edit, including compare-and-swap and any audit entry."""

    def __init__(self, path):
        self.path = path
        with self.transaction(True) as db:
            db.execute("""CREATE TABLE IF NOT EXISTS editions(
                       revision INTEGER PRIMARY KEY, content TEXT NOT NULL, reason TEXT NOT NULL,
                       issued INTEGER NOT NULL, source INTEGER, action TEXT NOT NULL)""")
            db.execute("""CREATE TABLE IF NOT EXISTS board(
                       id INTEGER PRIMARY KEY CHECK(id=1), serial INTEGER NOT NULL,
                       current INTEGER NOT NULL, draft TEXT, edited INTEGER)""")
            db.execute("INSERT OR IGNORE INTO editions VALUES(0,?,'初始空白版本',0,NULL,'initial')", (encode(EMPTY),))
            db.execute("INSERT OR IGNORE INTO board VALUES(1,0,0,NULL,NULL)")

    @contextmanager
    def transaction(self, write=False):
        with closing(sqlite3.connect(self.path, timeout=3)) as db, db:
            db.row_factory = sqlite3.Row
            db.execute("BEGIN IMMEDIATE" if write else "BEGIN")
            yield db

    @staticmethod
    def _edition(db, revision):
        row = db.execute("SELECT * FROM editions WHERE revision=?", (revision,)).fetchone()
        require(row is not None, "找不到历史版本")
        return json.loads(row["content"])

    def public(self, now):
        with self.transaction() as db:
            current = db.execute("SELECT current FROM board WHERE id=1").fetchone()[0]
            return public_view(self._edition(db, current), now)

    @classmethod
    def snapshot(cls, db, now):
        board = db.execute("SELECT * FROM board WHERE id=1").fetchone()
        live = cls._edition(db, board["current"])
        return {"now": now, "serial": board["serial"], "revision": board["current"],
                "live": live, "draft": json.loads(board["draft"]) if board["draft"] else None,
                "edited": board["edited"]}

    def read(self, now):
        with self.transaction() as db:
            return self.snapshot(db, now)

    def history(self, before):
        number(before, 0, 2**53 - 1, "请检查版本号")
        with self.transaction() as db:
            rows = db.execute("SELECT * FROM editions WHERE revision < ? ORDER BY revision DESC LIMIT 11", (before,))
            entries = [{**dict(row), "content": json.loads(row["content"])} for row in rows]
            return {"entries": entries[:10], "more": len(entries) > 10}

    def edit(self, action, data, now):
        keys = {"save": "serial config", "discard": "serial", "publish": "serial reason",
                "withdraw": "serial reason", "rollback": "serial reason revision"}
        require(action in keys)
        fields(data, keys[action])
        with self.transaction(True) as db:
            view = self.snapshot(db, now)
            if type(data["serial"]) is not int or data["serial"] != view["serial"]:
                raise Problem("其他窗口已更新，请先重新载入。你的内容尚未提交。", 409)
            draft, current = view["draft"], view["revision"]
            edited = None
            if action == "save":
                validate(data["config"])
                draft = data["config"]
                require(draft != view["live"], "与线上版本一致，无需保存")
                edited = now
            elif action == "discard":
                require(draft is not None, "没有可丢弃的草稿")
                draft = None
            else:
                plain(data["reason"], 2, 100, "操作说明")
                source = None
                if action == "publish":
                    require(draft is not None, "请先保存草稿")
                    new = draft
                    draft = None
                elif action == "rollback":
                    number(data["revision"], 0, current - 1, "只能恢复更早的版本")
                    source = data["revision"]
                    new = self._edition(db, source)
                else:
                    new = EMPTY
                validate(new)
                require(new != view["live"], "与线上版本一致")
                if action == "publish":
                    for name in ("notice", "event"):
                        if new[name] and new[name] != view["live"][name]:
                            require(new[name]["ends"] > now, "内容已过期，请更新结束时间")
                # Emergency withdrawal and rollback do not silently publish or lose a saved draft.
                if draft is not None:
                    if draft == new:
                        draft = None
                    else:
                        edited = view["edited"]
                current += 1
                db.execute("INSERT INTO editions VALUES(?,?,?,?,?,?)",
                           (current, encode(new), data["reason"], now, source, action))
            db.execute("UPDATE board SET serial=serial+1,current=?,draft=?,edited=? WHERE id=1",
                       (current, encode(draft) if draft is not None else None, edited))
            return self.snapshot(db, now)
