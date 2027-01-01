"""Test export checks in disposable repositories. / 使用临时仓库验证源码导出检查。"""
from contextlib import redirect_stdout
import io
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import check_public_source as check


class ExportTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        setting = patch.object(check, "ROOT", self.root)
        setting.start()
        self.addCleanup(setting.stop)
        self.git("init", "-q", "-b", "main")
        for name in ["LICENSE", "NOTICE", "THIRD_PARTY_NOTICES.md"]:
            (self.root / name).write_text("test document")
        self.commit()

    def git(self, *args, author="123+demo@users.noreply.github.com"):
        env = dict(os.environ)
        for field in ("GIT_AUTHOR", "GIT_COMMITTER"):
            env[field + "_NAME"] = "demo"
            env[field + "_EMAIL"] = author
        subprocess.run(["git", "-c", "commit.gpgsign=false", *args], check=True, cwd=self.root, env=env)

    def commit(self):
        self.git("add", ".")
        self.git("commit", "-qm", "Test fixture / 测试样例")

    def test_single_root_with_private_authors(self):
        self.assertEqual(check.initial_issues(), [])
        self.git("commit", "--amend", "--quiet", "--no-edit", author="demo@example.org")
        self.assertIn("non-private-email", check.initial_issues())
        self.git("tag", "example")
        self.assertIn("unexpected-history", check.initial_issues())

    def test_dirty_snapshot_and_extra_history(self):
        (self.root / "extra").write_text("example")
        self.assertIn("dirty-export", check.initial_issues())
        self.commit()
        self.assertIn("unexpected-history", check.initial_issues())

    def test_redaction_and_deleted_history(self):
        fake = "sk-" + "Z" * 28
        path = self.root / "example.p12"
        path.write_text(fake)
        self.commit()
        path.unlink()
        self.commit()
        report = io.StringIO()
        with redirect_stdout(report):
            self.assertEqual(check.scan(False), 0)
            self.assertEqual(check.scan(True), 1)
        self.assertIn("provider-token", report.getvalue())
        self.assertIn("restricted-file", report.getvalue())
        self.assertNotIn(fake, report.getvalue())
        self.assertNotIn(path.name, report.getvalue())


if __name__ == "__main__":
    unittest.main()
