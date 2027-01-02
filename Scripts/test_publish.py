"""Verify release ordering, allowlists and rollback offline. / 离线验证发布顺序、白名单和失败回退。"""
import hashlib
import os
from pathlib import Path
import tarfile
import tempfile
import unittest
from unittest.mock import patch

import beta
import publish_beta as publisher
import activate
import check


class ReleaseTests(unittest.TestCase):
    def test_build_tag(self):
        version, _ = beta.versions()
        self.assertTrue(beta.release_tag().startswith("v" + version))
        self.assertTrue(beta.notes())
        with patch.object(beta.plistlib, "loads",
                          return_value={"CFBundleShortVersionString": version, "FTReleaseTag": "v0.0.0"}):
            with self.assertRaises(ValueError):
                beta.release_tag()

    def test_order(self):
        ordered = ["v1.3.0", "v1.3.1-beta.1", "v1.3.1-beta.2", "v1.3.1-beta.10", "v1.3.1", "v1.3.2-beta.1"]
        self.assertEqual(sorted(reversed(ordered), key=activate.rank), ordered)
        for tag in ["1.3.1", "v1.3.1-beta.0", "v1.3.1-beta.01", "v1.3.1-beta.1/.."]:
            with self.assertRaises(ValueError):
                activate.rank(tag)

    def test_allowlist(self):
        old = b'FT_VERSIONS="1.2.0 1.3.0"\n'
        new = activate.versions(old, "1.3.1")
        self.assertEqual(new, b'FT_VERSIONS="1.2.0 1.3.0 1.3.1"\n')
        self.assertEqual(activate.versions(new, "1.3.1"), new)
        with self.assertRaises(ValueError):
            activate.versions(old, "1.3.1\n")
        with self.assertRaises(ValueError):
            activate.versions(b"UNEXPECTED=1", "1.3.1")

    def test_web_mirror_must_match_branch_and_tag(self):
        head, tag = "c" * 40, "v1.3.1-beta.1"
        branch = '{"commit":{"sha":"' + head + '"}}'
        tags = '[{"name":"' + tag + '","commit":{"sha":"' + head + '"}}]'
        with patch.object(publisher, "read", side_effect=[branch, tags]):
            publisher.mirror_state(head, tag)
        for invalid in ["[]", tags.replace(head, "a" * 40)]:
            with patch.object(publisher, "read", side_effect=[branch, invalid]), self.assertRaises(ValueError):
                publisher.mirror_state(head, tag)

    def test_site_platform_matching(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            html = (beta.ROOT / "Site/index.html").read_text()
            version, _ = beta.versions()
            names = beta.names(version)[:3]
            for name in names:
                (folder / name).write_text(name)
            output = publisher.site_digests(html, folder, beta.release_tag(), version)
            for name in names:
                self.assertIn(beta.sha256(folder / name), output.split(name)[-1].split("</article>")[0])
            with self.assertRaises(ValueError):
                publisher.site_digests(html.replace(names[1], names[0]), folder, beta.release_tag(), version)

    @unittest.skipIf(os.name == "nt", "POSIX symlinks / 需要 POSIX 符号链接")
    def test_deploy_restores_previous_release_then_retries(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            old = root / "releases/old"
            old.mkdir(parents=True)
            (old / "demo.mp4").write_bytes(b"demo")
            link = root / "current"
            link.symlink_to("releases/old")
            env = root / "versions"
            env.write_bytes(b'FT_VERSIONS="1.3.0"\n')
            feed = root / "active.json"
            feed.write_bytes(b"old")
            (root / "v1.json").write_bytes(b"new")
            archive = root / "site.tar"
            with tarfile.open(archive, "w") as tar:
                for name in ["index.html", "guide/index.html", "style.css", "main.js"]:
                    original = root / name
                    original.parent.mkdir(exist_ok=True)
                    original.write_text("v1.3.1-beta.1 digest")
                    tar.add(original, arcname=name)

            def record(body):
                if body == b"old":
                    return {"tag": "v1.3.0"}
                return dict(tag="v1.3.1-beta.1", schema=1, version="1.3.1",
                            packages={key: {"sha256": "digest"} for key in ("mac", "windows", "android")})

            def fetch(command):
                if command[-1].endswith("v1.json"):
                    return feed.read_bytes()
                return b"v1.3.1-beta.1 digest"

            args = (root, "a" * 40, beta.sha256(archive), hashlib.sha256(b"new").hexdigest())
            with patch.multiple(activate, WEB=root, CURRENT=link, FEED=feed, ENV=env, SERVICE=root), \
                 patch.object(activate, "restart"), patch.object(check, "verify", side_effect=record), \
                 patch.object(check, "health", side_effect=[ValueError(), None, None]), \
                 patch.object(activate.subprocess, "check_output", side_effect=fetch):
                with self.assertRaises(ValueError):
                    activate.install(*args)
                self.assertEqual(feed.read_bytes(), b"old")
                self.assertEqual(link.resolve(), old)
                self.assertEqual(env.read_bytes(), b'FT_VERSIONS="1.3.0"\n')
                activate.install(*args)
                activate.install(*args)
                self.assertNotEqual(link.resolve(), old)
                self.assertEqual((link / "demo.mp4").read_bytes(), b"demo")
                self.assertEqual(feed.read_bytes(), b"new")
                self.assertEqual(env.read_bytes(), b'FT_VERSIONS="1.3.0 1.3.1"\n')
