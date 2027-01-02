"""Exercise counters without using a public endpoint. / 在隔离环境测试计数服务。"""
import http.client
import json
import sys
import tempfile
import threading
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Service"))
import metrics


class CountTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        self.server = metrics.HTTPServer(("127.0.0.1", 0), metrics.Handler)
        self.server.versions = ("1.3.0",)
        thread = threading.Thread(target=self.run_server)
        thread.start()
        self.addCleanup(thread.join)
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)

    def run_server(self):
        db = metrics.open_db(Path(self.folder.name))
        self.server.db = db
        try:
            self.server.serve_forever(poll_interval=0.02)
        finally:
            db.close()

    def post(self, body, code, origin=metrics.ORIGIN, content_type="application/json"):
        c = http.client.HTTPConnection(*self.server.server_address, timeout=3)
        c.request("POST", "/api/v1/count", body, {"Origin": origin, "Content-Type": content_type})
        self.assertEqual(c.getresponse().status, code)
        c.close()

    def test_whitelist(self):
        good = dict(platform="mac", event="active", version="1.3.0")
        for patch in ({"ip": "test"}, {"platform": "unknown"}, {"event": "text"},
                      {"version": "9.9.9"}, {"version": []}, {"event": None}):
            self.post(json.dumps({**good, **patch}), 400)
        for raw in ("[]", "null", "{", '{"platform":"mac",' + json.dumps(good)[1:]):
            self.post(raw, 400)
        self.post("x" * 257, 413)
        self.post(json.dumps(good), 403, origin="https://example.net")
        self.post(json.dumps(good), 415, content_type="text/plain")

    def test_aggregate(self):
        for event in ("first", "upgrade", "active", "github", "github", "gitee"):
            self.post(json.dumps(dict(platform="mac", event=event, version="1.3.0")), 204)
        directory = Path(self.folder.name)
        db = metrics.open_db(directory)
        self.addCleanup(db.close)
        metrics.record(db, metrics.today() - metrics.dt.timedelta(days=365), ("mac", "1.3.0", "first"))
        metrics.maintain(db, directory)
        self.assertEqual(db.execute("SELECT COUNT(*) FROM counts").fetchone()[0], 5)
        self.assertEqual(metrics.report(db)["periods"]["1"]["mac 1.3.0"],
                         dict(first=1, upgrade=1, active=1, github=2, gitee=1))
        self.assertEqual(len(list(directory.glob("backup-*.sqlite"))), 1)
