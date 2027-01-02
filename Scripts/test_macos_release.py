"""Offline tests for distribution checks. / 离线验证发行流程。"""
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import uuid

import macos_bundle
import macos_release as release

TEAM = "DEMO000001"
FINGERPRINT = "A" * 40
SUBMISSION = str(uuid.uuid4())
SIGNING = release.Signing(TEAM, FINGERPRINT, "example")


def identity(label="Developer ID Application", signer=TEAM, thumbprint=FINGERPRINT):
    return f'  1) {thumbprint} "{label}: Example ({signer})"\n'


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)

    def test_reject_wrong_or_untrusted_identity(self):
        for listing in ("", identity("Apple Development"), identity("Developer ID Installer"),
                        identity(signer="DEMO000002"), identity().rstrip() + " (CSSMERR_TP_CERT_EXPIRED)",
                        identity() + identity(thumbprint="B" * 40)):
            with self.subTest(listing=listing), self.assertRaises(ValueError):
                release.select_identity(listing, TEAM, "")
        with self.assertRaises(ValueError):
            release.select_identity(identity(), TEAM, "C" * 40)
        self.assertEqual(release.select_identity(identity() + identity(thumbprint="B" * 40),
                                                 TEAM, FINGERPRINT.lower()), FINGERPRINT)

    def test_missing_profile_stops_before_submission(self):
        with patch.dict("os.environ", {"FT_APPLE_TEAM_ID": TEAM}, clear=True), \
                patch.object(release, "run", return_value=identity()) as runner, self.assertRaises(ValueError):
            release.preflight()
        self.assertFalse(any("submit" in call.args for call in runner.call_args_list))

    def test_check_runtime_team_and_time(self):
        details = f"TeamIdentifier={TEAM}\nAuthority=Developer ID Application: Example ({TEAM})\nTimestamp=Date\nflags=0x10000(runtime)"
        release.check_details(details, TEAM, True)
        for invalid in (details.replace("Timestamp=Date", "Timestamp=none"),
                        details.replace("Timestamp=", "Signed Time="), details.replace("runtime", "none"),
                        details.replace("Application", "Installer"), details.replace(TEAM, "DEMO000002")):
            with self.assertRaises(ValueError):
                release.check_details(invalid, TEAM, True)

    def test_only_matching_accepted_log_can_proceed(self):
        sha = "7" * 64
        valid = dict(jobId=SUBMISSION, sha256=sha, status="Accepted", statusCode=0, issues=None)
        release.validate_ticket(valid, SUBMISSION, sha)
        for patch_log in (dict(status="Invalid"), dict(statusCode=4000), dict(sha256="0" * 64),
                          dict(jobId=str(uuid.uuid4())), dict(issues=[{"severity": "warning"}])):
            with self.assertRaises(ValueError):
                release.validate_ticket({**valid, **patch_log}, SUBMISSION, sha)

    def pending(self):
        folder = self.root / "pending" / SUBMISSION
        folder.mkdir(parents=True)
        dmg = folder / "test.dmg"
        dmg.write_bytes(b"demo")
        (folder / "receipt.json").write_text(json.dumps(dict(team=TEAM, identity=FINGERPRINT, sha256=release.digest(dmg))))
        return dmg

    def test_modified_or_replaced_image_is_rejected(self):
        dmg = self.pending()
        release.validate_pending(dmg.parent, SIGNING)
        with self.assertRaises(ValueError):
            release.validate_pending(dmg.parent, release.Signing(TEAM, "B" * 40, "example"))
        dmg.write_bytes(b"changed")
        with self.assertRaises(ValueError):
            release.validate_pending(dmg.parent, SIGNING)

    def test_resume_after_staple_failure_preserves_original(self):
        dmg = self.pending()
        ready = self.root / "ready"
        calls = []

        def fixture(*command):
            calls.append(command[:3])
            if "wait" in command:
                return json.dumps(dict(status="Accepted"))
            if "log" in command:
                command[-1].write_text(json.dumps(dict(status="Accepted", statusCode=0, jobId=SUBMISSION,
                                                       sha256=release.digest(dmg), issues=None)))
            if "staple" in command:
                command[-1].write_bytes(b"stapled")
            if "validate" in command and calls.count(("xcrun", "stapler", "validate")) == 1:
                raise RuntimeError("invalid staple")
            if "attach" in command:
                (command[-2] / "Applications").symlink_to("/Applications")
            if "detach" in command:
                (command[-1] / "Applications").unlink()
            return ""

        with patch.object(release, "PENDING", dmg.parent.parent), patch.object(release, "READY", ready), \
                patch.object(release, "run", side_effect=fixture), patch.object(release, "verify_signature"), \
                patch.object(release, "check_app"), patch("builtins.print"):
            with self.assertRaises(RuntimeError):
                release.finish(SUBMISSION, SIGNING)
            self.assertFalse((ready / SUBMISSION).exists())
            self.assertEqual(dmg.read_bytes(), b"demo")
            release.finish(SUBMISSION, SIGNING)
        result = ready / SUBMISSION / dmg.name
        self.assertEqual(result.read_bytes(), b"stapled")
        self.assertEqual((result.parent / "SHA256SUMS.txt").read_text(), f"{release.digest(result)}  test.dmg\n")
        self.assertFalse(any("submit" in call for call in calls))

    def test_hosted_build_path_exception_only_applies_to_upstream_whisper(self):
        app = self.root / "FastTranslate.app"
        binary = app / "Contents/MacOS/FastTranslate"
        whisper = app / "Contents/Frameworks/whisper.framework/Versions/A/whisper"
        binary.parent.mkdir(parents=True)
        whisper.parent.mkdir(parents=True)
        for directory in [app, *app.rglob("*")]:
            directory.chmod(0o755)
        home = Path("/") / "Users" / "runner"
        upstream = str(home / "work/whisper.cpp/whisper.cpp/upstream.c").encode()
        local = str(home / "work/project/example.swift").encode()
        header = bytes.fromhex("cffaedfe")
        binary.write_bytes(header)
        whisper.write_bytes(header + upstream)
        for path in (binary, whisper):
            path.chmod(0o755)
        with patch.object(Path, "home", return_value=home):
            self.assertEqual(len(macos_bundle.inspect(app)), 2)
            whisper.write_bytes(header + upstream + local)
            with self.assertRaises(ValueError):
                macos_bundle.inspect(app)
            whisper.write_bytes(header + upstream)
            binary.write_bytes(header + upstream)
            with self.assertRaises(ValueError):
                macos_bundle.inspect(app)

    def test_reject_local_path_or_external_link(self):
        app = self.root / "Example.app"
        binary = app / "Contents/MacOS/FastTranslate"
        binary.parent.mkdir(parents=True)
        binary.write_bytes(bytes.fromhex("cffaedfe"))
        for item in (app, binary.parent.parent, binary.parent, binary):
            item.chmod(0o755)
        self.assertEqual(macos_bundle.inspect(app), [binary.resolve()])
        for mode in (0o700, 0o777):
            binary.parent.chmod(mode)
            with self.assertRaises(ValueError):
                macos_bundle.inspect(app)
        binary.parent.chmod(0o755)
        data = app / "example"
        data.write_text(str(Path.home() / "example"))
        with self.assertRaises(ValueError):
            macos_bundle.inspect(app)
        data.unlink()
        data.symlink_to(self.root)
        with self.assertRaises(ValueError):
            macos_bundle.inspect(app)


if __name__ == "__main__":
    unittest.main()
