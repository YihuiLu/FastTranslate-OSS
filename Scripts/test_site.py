"""Check the static site and release links. / 检查静态官网与发布链接。"""
import re
import unittest
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
SITE = ROOT / "Site"
BASE = "https://translate.maker3dtech.com/"
RELEASES = "https://github.com/YihuiLu/FastTranslate-OSS/releases/download/"
MIRROR = "https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/"


class Page(HTMLParser):
    def __init__(self, path):
        super().__init__()
        self.links = []
        self.ids = []
        self.feed(path.read_text(encoding="utf-8"))

    def handle_starttag(self, tag, attrs):
        for key, value in attrs:
            if key in {"src", "href", "poster"}:
                self.links.append(value)
            if key == "id":
                self.ids.append(value)


class SiteTests(unittest.TestCase):
    def test_links(self):
        pages = {file: Page(file) for file in SITE.rglob("*.html")}
        self.assertIn(SITE / "guide/index.html", pages)
        self.assertIn(SITE / "index.html", pages)
        for file, page in pages.items():
            self.assertEqual(len(page.ids), len(set(page.ids)))
            for link in page.links:
                url = urlsplit(link)
                if url.scheme:
                    self.assertEqual(url.scheme, "https")
                    continue
                dest = (file.parent / url.path).resolve() if url.path else file
                if dest.is_dir():
                    dest = dest / "index.html"
                self.assertIn(SITE, dest.parents)
                self.assertTrue(dest.is_file(), link)
                if url.fragment:
                    self.assertIn(url.fragment, pages[dest].ids)
        css = (SITE / "style.css").read_text(encoding="utf-8")
        js = (SITE / "main.js").read_text(encoding="utf-8")
        for asset in re.findall(r"url\((assets/[^)]+)\)", css):
            self.assertTrue((SITE / asset).is_file(), asset)

    def test_demo_chapters(self):
        html = (SITE / "index.html").read_text(encoding="utf-8")
        js = (SITE / "main.js").read_text(encoding="utf-8")
        keys = re.findall(r'data-view="(\w+)"', html)
        self.assertEqual(len(keys), 4)
        previous = 0
        for key in keys:
            scene = re.search(rf'^    {key}: \[(.+)\]', js, re.MULTILINE)
            self.assertIsNotNone(scene, key)
            parts = re.findall(r'"([^"]+)"', scene.group(1))
            self.assertTrue((SITE / "assets" / (parts[4] + ".webp")).is_file())
            start, end = map(float, parts[-1].split(","))
            self.assertLessEqual(previous, start)
            self.assertLess(start, end)
            self.assertLessEqual(end, 30)
            if key == keys[0]:
                self.assertIn("#t=" + parts[-1], html)
            previous = end

    def test_release_and_demo(self):
        home = (SITE / "index.html").read_text(encoding="utf-8")
        guide = (SITE / "guide/index.html").read_text(encoding="utf-8")
        packages = [link for link in Page(SITE / "index.html").links
                    if link.startswith(RELEASES) and link.endswith((".dmg", ".apk", ".exe"))]
        self.assertEqual(len(packages), 3)
        self.assertEqual(len(set(re.findall(r"<code>([a-f0-9]{64})</code>", home))), 3)
        video = re.search(r'<video [^>]*src="([^"]+\.mp4)"', home).group(1)
        self.assertTrue(video.startswith(BASE))
        for readme in ["README.md", "README.en.md"]:
            text = (ROOT / readme).read_text(encoding="utf-8")
            self.assertIn(BASE + "guide/", text)
            self.assertIn(video, text)
            for package in packages:
                for link in (package, package.replace(RELEASES, MIRROR)):
                    self.assertIn(link, text)
                    self.assertIn(link, guide)
                    self.assertIn(link, home)

    def test_mirror_matches_release(self):
        for page in ("index.html", "guide/index.html"):
            links = Page(SITE / page).links
            for url in links:
                if url.startswith(RELEASES):
                    self.assertIn(url.replace(RELEASES, MIRROR), links)
                if url.startswith(MIRROR) and not url.endswith("/Install.md"):
                    self.assertIn(url.replace(MIRROR, RELEASES), links)
