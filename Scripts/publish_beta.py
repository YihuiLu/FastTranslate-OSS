"""Prepare, publish and verify one public beta. / 准备、发布并核验一次公开测试版。"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import re
import plistlib
import shutil
import subprocess
import sys
import tempfile

import beta
from sign_feed import packages, verify

REPO = "YihuiLu/FastTranslate-OSS"
GITHUB = f"https://github.com/{REPO}"
GITEE = "https://gitee.com/yifeilu/FastTranslate-OSS"
MIRROR = "git@gitee.com:yifeilu/FastTranslate-OSS.git"
ROOT = beta.ROOT


def run(*args, **kwargs):
    subprocess.run(args, cwd=ROOT, check=True, **kwargs)


def read(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def site_digests(html, assets, tag, version):
    for name in beta.names(version)[:3]:
        url = f"{GITHUB}/releases/download/{tag}/{name}"
        articles = [part for part in html.split("</article>") if '"' + url + '"' in part]
        require(len(articles) == 1, "Missing or duplicate download / 下载入口缺失或重复")
        item = articles[0].split("<article>")[-1]
        hashes = re.findall(r"<code>([a-f0-9]{64})</code>", item)
        require(len(hashes) == 1, "Expected one checksum per platform / 每个平台需要一个校验值")
        html = html.replace(item, item.replace(hashes[0], beta.sha256(assets / name)))
    return html


def verify_image(image, tag, version):
    with tempfile.TemporaryDirectory() as temp:
        mount = Path(temp) / "volume"
        mount.mkdir()
        run("hdiutil", "attach", "-quiet", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount, image)
        try:
            app = mount / "FastTranslate.app"
            run("codesign", "--verify", "--deep", "--strict", app)
            info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
            require(info.get("FTReleaseTag") == tag and info.get("CFBundleShortVersionString") == version
                    and info.get("CFBundleIdentifier") == "com.local.fasttranslate"
                    and not (app / "Contents/Resources/QwenRuntime").exists(),
                    "Check Mac package version and channel / 请核对 Mac 版本和公开渠道")
        finally:
            run("hdiutil", "detach", "-quiet", mount)


def prepare(folder, tag, version, code, writing):
    if writing and not (folder / "Install.md").exists():
        shutil.copyfile(ROOT / "Docs/Install.md", folder / "Install.md")
    sums = folder / beta.SUMS
    create = writing and not sums.exists()
    content = beta.manifest(folder, version, create).encode("ascii")
    beta.verify_inputs(folder, version, code)
    if sys.platform == "darwin":
        verify_image(folder / beta.names(version)[0], tag, version)
    if create:
        with sums.open("xb") as out:
            out.write(content)
    require(sums.read_bytes() == content, "Changed assets / 文件与校验清单不符")
    home = ROOT / "Site/index.html"
    before = home.read_text(encoding="utf-8")
    after = site_digests(before, folder, tag, version)
    if before != after:
        require(writing, "Site checksums differ / 官网校验值不符")
        home.write_text(after, encoding="utf-8")
    return {p.name: beta.sha256(p) for p in sorted(folder.iterdir())}


def check_sources(tag):
    require(read("git", "branch", "--show-current") == "main" and not read("git", "status", "--porcelain"),
            "Use a clean main checkout / 请使用干净的主分支")
    require(read("git", "remote", "get-url", "origin") in
            [GITHUB + ".git", "git@github.com:" + REPO + ".git"], "Check origin / 请核对主仓库")
    run(sys.executable, "Scripts/check_public_source.py")
    run(sys.executable, "-m", "unittest", "discover", "-s", "Scripts")
    head = read("git", "rev-parse", "HEAD")
    if read("git", "tag", "--list", tag):
        require(read("git", "rev-list", "-1", tag) == head, "Tag conflict / 标签冲突")
    return head


def remote_state(remote, head, tag, allow_new=False):
    refs = {ref: sha for sha, ref in (s.split() for s in read(
        "git", "ls-remote", remote, "refs/heads/main", "refs/tags/" + tag).splitlines())}
    main = refs["refs/heads/main"]
    commit = refs.get("refs/tags/" + tag)
    if allow_new:
        run("git", "merge-base", "--is-ancestor", main, head)
        require(commit in (None, head), "Remote tag conflict / 远端标签冲突")
    else:
        require(main == commit == head, "Remote revision mismatch / 远端提交不一致")


def mirror_state(head, tag, allow_new=False):
    api = GITEE.replace("gitee.com/", "gitee.com/api/v5/repos/")

    def query(path):
        return json.loads(read("curl", "-qfsS", "--max-time", "20", "--retry", "2", api + path))

    commit = query("/branches/main")["commit"]["sha"]
    require(re.fullmatch("[a-f0-9]{40}", commit), "Invalid mirror revision")
    if allow_new:
        run("git", "merge-base", "--is-ancestor", commit, head)
    else:
        require(commit == head, "Synchronize the mirror branch / 请同步 Gitee 主线")
    for page in range(1, 101):
        tags = query(f"/tags?per_page=100&page={page}")
        for item in tags:
            if item["name"] == tag:
                require(item["commit"]["sha"] == head, "Mirror tag conflict / Gitee 标签冲突")
                return
        if len(tags) < 100:
            require(allow_new, "Synchronize the mirror tag / 请同步 Gitee 标签")
            return
    raise ValueError("Incomplete mirror tag list")


def publish(folder, tag, head, expected, web):
    remotes = ("origin",) if web else ("origin", MIRROR)
    if web:
        mirror_state(head, tag, allow_new=True)
    for remote in remotes:
        remote_state(remote, head, tag, allow_new=True)
    if not read("git", "tag", "--list", tag):
        run("git", "tag", tag, head)
    for remote in remotes:
        run("git", "push", remote, "main", "refs/tags/" + tag)
        remote_state(remote, head, tag)
    # Resume an existing draft without replacing any uploaded file. / 恢复已有草稿，不覆盖已上传文件。
    listing = json.loads(read("gh", "release", "list", "-R", REPO, "--limit", "100", "--json", "tagName"))
    if not any(r["tagName"] == tag for r in listing):
        run("gh", "release", "create", tag, "-R", REPO, "--verify-tag", "--draft", "--prerelease",
            "--title", "FastTranslate " + tag + " · Update controls / 更新体验优化",
            "--notes-file", ROOT / "Docs/Release.md")
    fields = "isDraft,isPrerelease,assets,body"
    release = json.loads(read("gh", "release", "view", tag, "-R", REPO, "--json", fields))
    require(release["isPrerelease"] and release["body"].replace("\r\n", "\n").strip() ==
            (ROOT / "Docs/Release.md").read_text().strip(), "Review GitHub release / 检查发布说明与预发布状态")
    present = {item["name"] for item in release["assets"]}
    missing = set(expected) - present
    require(present <= set(expected), "Unexpected GitHub assets / 发现意外的附件")
    if missing:
        require(release["isDraft"], "Published release incomplete / 已公开的发行版附件缺失")
        run("gh", "release", "upload", tag, "-R", REPO, *(folder / n for n in sorted(missing)))
    with tempfile.TemporaryDirectory() as tmp:
        run("gh", "release", "download", tag, "-R", REPO, "--dir", tmp)
        require({p.name: beta.sha256(p) for p in Path(tmp).iterdir()} == expected,
                "GitHub round trip failed / GitHub 附件回读失败")
    if release["isDraft"]:
        run("gh", "release", "edit", tag, "-R", REPO, "--draft=false", "--prerelease")


def audit(tag, expected):
    def download(item):
        host, name = item
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / name
            run("curl", "-qfsSL", "--proto", "=https", "--proto-redir", "=https",
                "--max-time", "300", "--connect-timeout", "20", "--retry", "3", "--retry-all-errors",
                "--max-filesize", str(200 * 1024 * 1024), "-o", path,
                f"{host}/releases/download/{tag}/{name}")
            require(beta.sha256(path) == expected[name], "Download mismatch / 下载文件校验不符")
            print(host, name, "OK", flush=True)
    with ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(download, [(host, name) for host in (GITHUB, GITEE) for name in expected]))


def activate(args, tag, version, head, expected):
    require(args.key and args.ssh and re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9._@-]*", args.ssh),
            "Supply signing key and server / 需要指定签发密钥和服务器")
    target = args.ssh
    flags = ["-o", "BatchMode=yes", "-o", "ConnectTimeout=12"]
    if args.identity:
        flags.extend(["-i", str(args.identity), "-o", "IdentitiesOnly=yes"])
    with tempfile.TemporaryDirectory() as tmp:
        feed = Path(tmp) / "v1.json"
        run(sys.executable, "Scripts/sign_feed.py", args.folder, "--tag", tag, "--key", args.key, "--output", feed)
        record = verify(feed.read_bytes())
        require(record == dict(schema=1, version=version, tag=tag, notes=beta.notes(),
                               packages=packages(args.folder, version)), "Feed mismatch / 清单不一致")
        require({p.name: beta.sha256(p) for p in args.folder.iterdir()} == expected,
                "Local packages changed during audit / 验收期间发布文件已变动")
        for key, name in zip(("mac", "windows", "android"), beta.names(version)):
            require(record["packages"][key]["sha256"] == expected[name], "Unaudited asset / 签发内容与回读不一致")
        archive = Path(tmp) / "site.tar"
        run("git", "archive", "--format=tar", "-o", archive, head + ":Site",
            "index.html", "style.css", "main.js", "guide/index.html", "assets")
        remote = read("ssh", *flags, target, "umask 077; mktemp -d /tmp/ft-release.XXXXXXXXXX")
        require(re.fullmatch(r"/tmp/ft-release\.[a-zA-Z0-9]{10}", remote), "Invalid deployment path")
        try:
            run("scp", "-q", *flags, feed, archive, target + ":" + remote + "/")
            with (ROOT / "Service/activate.py").open("rb") as code:
                run("ssh", *flags, target, "python3", "-IB", "-", remote, head, beta.sha256(archive),
                    beta.sha256(feed), stdin=code)
        finally:
            run("ssh", *flags, target, "rm -f " + remote + "/site.tar " + remote + "/v1.json && rmdir " + remote)
        for url, file in [("/updates/v1.json", feed), ("/", ROOT / "Site/index.html"),
                          ("/guide/", ROOT / "Site/guide/index.html")]:
            live = subprocess.check_output(["curl", "-qfsS", "--retry", "2", "--max-time", "20",
                                            "https://translate.maker3dtech.com" + url])
            require(live == file.read_bytes(), "Recheck public site / 公网回读不符")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["prepare", "publish", "audit", "activate"])
    parser.add_argument("folder", type=Path)
    parser.add_argument("--mirror-web", action="store_true",
                        help="Use Gitee web sync and verify public refs / 使用 Gitee 网页同步并核查公开引用")
    parser.add_argument("--key", type=Path)
    parser.add_argument("--ssh")
    parser.add_argument("--identity", type=Path)
    args = parser.parse_args()
    args.folder = args.folder.resolve(strict=True)
    version, code = beta.versions()
    tag = beta.release_tag()
    require("-beta." in tag, "Pre-releases only / 仅供测试版使用")
    expected = prepare(args.folder, tag, version, code, args.action == "prepare")
    if args.action == "prepare":
        print(tag, "prepared / 已准备")
        return
    head = check_sources(tag)
    if args.action == "publish":
        publish(args.folder, tag, head, expected, args.mirror_web)
        if args.mirror_web:
            print("Sync Gitee main and tags from GitHub. / 请在 Gitee 网页同步 GitHub 主线和标签。")
        print("Publish the same five files as a Gitee pre-release, then activate. / 请将相同五个附件发布到 Gitee 预发布后再切换官网。")
        print(GITEE + "/releases/new", tag)
        return
    remote_state("origin", head, tag)
    if args.mirror_web:
        mirror_state(head, tag)
    else:
        remote_state(MIRROR, head, tag)
    audit(tag, expected)
    if args.action == "activate":
        activate(args, tag, version, head, expected)


if __name__ == "__main__":
    main()
