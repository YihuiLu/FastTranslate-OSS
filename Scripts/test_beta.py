"""Check the release file allowlist and build versions. / 检查发布文件白名单和版本。"""
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import beta


class BetaTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)
        self.version, self.code = beta.versions()
        self.names = beta.names(self.version)
        for name in self.names:
            (self.folder / name).write_text("sample")

    def test_replacement_changes_digest(self):
        result = beta.manifest(self.folder, self.version, writing=True)
        self.assertEqual(len(result.splitlines()), 4)
        (self.folder / beta.SUMS).write_text(result)
        self.assertEqual(beta.manifest(self.folder, self.version), result)
        (self.folder / self.names[0]).write_text("changed")
        self.assertNotEqual(beta.manifest(self.folder, self.version), result)

    def test_reject_unexpected_input_or_missing_file(self):
        unexpected = self.folder / "private.txt"
        unexpected.touch()
        with self.assertRaises(ValueError):
            beta.manifest(self.folder, self.version, writing=True)
        unexpected.unlink()
        path = self.folder / self.names[1]
        path.unlink()
        with self.assertRaises(ValueError):
            beta.manifest(self.folder, self.version, writing=True)
        path.symlink_to(self.names[0])
        with self.assertRaises(ValueError):
            beta.manifest(self.folder, self.version, writing=True)

    def test_reject_version_mismatch(self):
        with patch("beta.plistlib.loads", return_value={"CFBundleShortVersionString": "0.0.0"}):
            with self.assertRaises(ValueError):
                beta.versions()

    def test_reject_payload_without_dmg_trailer(self):
        with self.assertRaises((OSError, ValueError)):
            beta.verify_inputs(self.folder, self.version, self.code)


if __name__ == "__main__":
    unittest.main()
