"""Count fixed categories. Never store individual requests. / 只累计固定分类，不保存单次请求。"""
import argparse
import datetime as dt
import json
import re
import sqlite3
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

ROOT = Path("/var/lib/fasttranslate")
ORIGIN = "https://translate.maker3dtech.com"
PLATFORMS = ("mac", "windows", "android")
EVENTS = ("first", "upgrade", "active", "github", "gitee")
VERSION = re.compile(r"[1-9][0-9]?\.[0-9]{1,2}\.[0-9]{1,3}")
TZ = dt.timezone(dt.timedelta(hours=8))


def today():
    return dt.datetime.now(TZ).date()


def open_db(directory):
    db = sqlite3.connect(directory / "counts.sqlite", timeout=1)
    db.execute("""CREATE TABLE IF NOT EXISTS counts(
        day TEXT, platform TEXT, version TEXT, event TEXT, n INTEGER NOT NULL,
        PRIMARY KEY(day,platform,version,event)) WITHOUT ROWID""")
    return db


def accept(raw, versions):
    if not 0 < len(raw) <= 256:
        return None
    try:
        pairs = json.loads(raw.decode("ascii"), object_pairs_hook=tuple)
    except (ValueError, RecursionError):
        return None
    if not isinstance(pairs, tuple) or len(pairs) != 3:
        return None
    payload = dict(pairs)
    if set(payload) != {"platform", "version", "event"}:
        return None
    platform, version, event = (payload[key] for key in ("platform", "version", "event"))
    if platform not in PLATFORMS or event not in EVENTS or version not in versions:
        return None
    return platform, version, event


def record(db, day, values):
    with db:
        db.execute("""INSERT INTO counts VALUES(?,?,?,?,1)
            ON CONFLICT(day,platform,version,event) DO UPDATE SET n=n+1""",
                   (day.isoformat(), *values))


class Handler(BaseHTTPRequestHandler):
    timeout = 3

    def log_message(self, *args):
        pass

    def respond(self, status):
        self.send_response_only(status)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_GET(self):
        if self.path != "/health":
            return self.respond(404)
        try:
            self.server.db.execute("SELECT 1 FROM counts LIMIT 1")
        except sqlite3.Error:
            return self.respond(503)
        self.respond(204)

    def do_POST(self):
        if self.path != "/api/v1/count":
            return self.respond(404)
        if self.headers.get("Origin", ORIGIN) != ORIGIN:
            return self.respond(403)
        if self.headers.get_content_type() != "application/json":
            return self.respond(415)
        length = self.headers.get("Content-Length", "")
        if (not re.fullmatch("[0-9]{1,3}", length) or int(length) > 256
                or len(self.headers.get_all("Content-Length")) != 1 or "Transfer-Encoding" in self.headers):
            return self.respond(413)
        fields = accept(self.rfile.read(int(length)), self.server.versions)
        if not fields:
            return self.respond(400)
        try:
            record(self.server.db, today(), fields)
        except sqlite3.Error:
            return self.respond(503)
        self.respond(204)


def serve(directory, versions):
    if not versions or any(not VERSION.fullmatch(x) for x in versions):
        raise ValueError("Missing or invalid versions / 缺少版本或版本号无效")
    with HTTPServer(("127.0.0.1", 18759), Handler) as server:
        server.versions = tuple(versions)
        server.db = open_db(directory)
        try:
            server.serve_forever()
        finally:
            server.db.close()


def report(db):
    start = today()
    out = {}
    for days in (1, 7, 30, 365):
        after = (start - dt.timedelta(days=days - 1)).isoformat()
        rows = {}
        for platform, version, event, total in db.execute("""
                SELECT platform, version, event, SUM(n) FROM counts
                WHERE day>=? AND day<=? GROUP BY platform,version,event ORDER BY platform,version""",
                (after, start.isoformat())):
            rows.setdefault(platform + " " + version, dict.fromkeys(EVENTS, 0))[event] = total
        out[str(days)] = rows
    return {"day": start.isoformat(), "periods": out}


def maintain(db, directory):
    date = today()
    with db:
        db.execute("DELETE FROM counts WHERE day<?", ((date - dt.timedelta(days=364)).isoformat(),))
    if db.execute("PRAGMA quick_check").fetchone() != ("ok",):
        raise RuntimeError("Database check failed / 数据库核对未通过")
    tmp = directory / ".snapshot"
    dest = sqlite3.connect(tmp)
    try:
        db.backup(dest)
    finally:
        dest.close()
    tmp.replace(directory / f"backup-{date.isoformat()}.sqlite")
    for old in sorted(directory.glob("backup-????-??-??.sqlite"))[:-7]:
        old.unlink()


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("action", choices=["serve", "report", "maintain"])
    cli.add_argument("versions", nargs="*")
    cli.add_argument("--directory", type=Path, default=ROOT)
    args = cli.parse_args()
    if args.action == "serve":
        serve(args.directory, args.versions)
    else:
        conn = open_db(args.directory)
        try:
            if args.action == "maintain":
                maintain(conn, args.directory)
            else:
                print(json.dumps(report(conn), indent=2))
        finally:
            conn.close()
