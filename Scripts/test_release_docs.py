"""Check the public download and gallery links. / 校验公开下载及演示链接。"""
import re
import unittest
from pathlib import Path
from urllib.parse import unquote, urlsplit

import beta


class ReleaseDocumentationTests(unittest.TestCase):
    def test_beta_downloads(self):
        version, _ = beta.versions()
        target = f"v{version}-beta.1"
        expected = set(beta.names(version)) - {"Install.md"} | {beta.SUMS}
        for doc in ("README.md", "README.en.md", "Docs/Install.md", "Docs/Install.en.md"):
            with self.subTest(doc=doc):
                content = (beta.ROOT / doc).read_text(encoding="utf-8")
                downloads = re.findall(r"FastTranslate-OSS/releases/download/([^/]+)/([^\s)]+)", content)
                self.assertEqual({(target, asset) for asset in expected}, set(downloads))

    def test_relative_links_and_images(self):
        referenced = set()
        pages = [*beta.ROOT.glob("README*.md"), *(beta.ROOT / "Docs").glob("*.md")]
        for doc in pages:
            for link in re.findall(r'(?:\]\(|(?:src|href)=")([^ )"]+)', doc.read_text(encoding="utf-8")):
                url = urlsplit(link)
                if url.scheme or url.netloc:
                    continue
                path = (doc.parent / unquote(url.path)).resolve() if url.path else doc
                with self.subTest(doc=doc.name, link=link):
                    self.assertIn(beta.ROOT, path.parents)
                    self.assertTrue(path.exists())
                    self.assertIn(path.name, {entry.name for entry in path.parent.iterdir()})
                    if path.parent == beta.ROOT / "Docs" / "Media":
                        referenced.add(path.name)
                    if url.fragment and path.suffix == ".md":
                        page = path.read_text(encoding="utf-8")
                        slugs = {re.sub(r"[^\w\s-]", "", h.strip().lower()).replace(" ", "-")
                                 for h in re.findall(r"^#+ (.+)", page, re.MULTILINE)}
                        slugs.update(re.findall(r'(?:id|name)="([^"]+)"', page))
                        self.assertIn(unquote(url.fragment), slugs)
        self.assertEqual({p.name for p in (beta.ROOT / "Docs" / "Media").iterdir()
                          if p.suffix in {".gif", ".svg", ".webp"}}, referenced)
