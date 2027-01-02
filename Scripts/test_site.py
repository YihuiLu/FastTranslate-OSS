"""Check the static site and release links. / 检查静态官网与发布链接。"""
import json
import re
import unittest
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
SITE = ROOT / "Site"
BASE = "https://translate.maker3dtech.com/"
FULL_DEMO = BASE + "fasttranslate-130-full.mp4"
QUICK_DEMO = BASE + "fasttranslate-130-15s.mp4"
RELEASES = "https://github.com/YihuiLu/FastTranslate-OSS/releases/download/"
MIRROR = "https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/"


class Page(HTMLParser):
    def __init__(self, path):
        super().__init__()
        self.links = []
        self.ids = []
        self.hrefs = {}
        self.videos = []
        self.views = []
        self.feed(path.read_text(encoding="utf-8"))

    def handle_starttag(self, tag, attrs):
        attributes = dict(attrs)
        if tag == "a" and "id" in attributes:
            self.hrefs[attributes["id"]] = attributes.get("href")
        if tag == "video":
            self.videos.append(attributes.get("src"))
        for key, value in attrs:
            if key in {"src", "href", "poster"}:
                self.links.append(value)
            if key == "id":
                self.ids.append(value)
            if key == "data-view":
                self.views.append(value)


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

    def test_language_checker(self):
        source = (ROOT / "Quality/languages.json").read_bytes()
        self.assertEqual(source, (SITE / "assets/languages.json").read_bytes())
        languages = json.loads(source)
        self.assertEqual(len(languages), 92)
        self.assertEqual(len({row["code"] for row in languages}), 92)
        speech = [row["asr"] for row in languages if row["asr"]]
        expected = "zh yue en ja de ko ru fr pt ar it es hi id th tr uk vi cs da fil fi is ms no pl sv"
        self.assertCountEqual(speech, expected.split())
        mapping = {row["asr"]: row["code"] for row in languages if row["asr"]}
        self.assertEqual({key: val for key, val in mapping.items() if key != val},
                         {"fil": "tl", "no": "nb"})
        for row in languages:
            expected_tier = ("core" if row["code"] in ("zh", "en") else
                             "extended" if row["asr"] and row["asr"] not in ("yue", "fil", "no")
                             else "experimental")
            self.assertEqual(row["tier"], expected_tier, row["code"])
            self.assertTrue(row["zh"] and row["name"])
        self.assertTrue({"langA", "langB", "swapPair", "pairResult"}.issubset(Page(SITE / "index.html").ids))

    def test_demo_links(self):
        home = Page(SITE / "index.html")
        self.assertEqual(home.hrefs.get("play"), FULL_DEMO)
        self.assertEqual(home.hrefs.get("quick"), QUICK_DEMO)
        self.assertEqual(home.videos, [FULL_DEMO])

    def test_demo_chapters(self):
        home = Page(SITE / "index.html")
        js = (SITE / "main.js").read_text(encoding="utf-8")
        chapters = {"meeting": (5, 12), "media": (12, 17), "talk": (17, 22), "select": (22, 27)}
        self.assertEqual(home.views, list(chapters))
        previous = 0
        for key in home.views:
            scene = re.search(rf'^    {key}: \[(.+)\]', js, re.MULTILINE)
            self.assertIsNotNone(scene, key)
            parts = re.findall(r'"([^"]+)"', scene.group(1))
            self.assertTrue((SITE / "assets" / (parts[4] + ".webp")).is_file())
            start, end = map(float, parts[-1].split(","))
            self.assertEqual((start, end), chapters[key], key)
            self.assertLessEqual(previous, start)
            self.assertLess(start, end)
            self.assertLessEqual(end, 40)
            if key == home.views[0]:
                self.assertEqual(home.hrefs.get("clip"), FULL_DEMO + "#t=" + parts[-1])
            previous = end

    def test_release_and_demo(self):
        home = (SITE / "index.html").read_text(encoding="utf-8")
        guide = (SITE / "guide/index.html").read_text(encoding="utf-8")
        packages = [link for link in Page(SITE / "index.html").links
                    if link.startswith(RELEASES) and link.endswith((".dmg", ".apk", ".exe"))]
        self.assertEqual(len(packages), 3)
        self.assertEqual(len(set(re.findall(r"<code>([a-f0-9]{64})</code>", home))), 3)
        for readme in ["README.md", "README.en.md"]:
            text = (ROOT / readme).read_text(encoding="utf-8")
            self.assertIn(BASE + "guide/", text)
            for video in (FULL_DEMO, QUICK_DEMO):
                self.assertIn(f"]({video})", text, readme)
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
