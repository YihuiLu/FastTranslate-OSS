"""Switch an audited release on the web host. / 在官网服务器切换已核验的版本。"""
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile

SERVICE = Path("/opt/fasttranslate")
WEB = Path("/www/wwwroot/translate.maker3dtech.com")
ENV = Path("/etc/fasttranslate-versions")
CURRENT = WEB / "current"
FEED = SERVICE / "v1.json"
NUMBER = r"(?:0|[1-9][0-9]{0,3})"


def rank(tag):
    match = re.fullmatch(rf"v({NUMBER})\.({NUMBER})\.({NUMBER})(?:-beta\.([1-9][0-9]{{0,8}}))?", tag)
    if not match:
        raise ValueError("Invalid release tag")
    return tuple(int(s) if s is not None else 10**9 for s in match.groups())


def versions(old, version):
    line = re.fullmatch(rb'FT_VERSIONS="([0-9. ]+)"\n?', old)
    if not line:
        raise ValueError("Review version allowlist")
    accepted = line[1].decode().split()
    for item in [*accepted, version]:
        if not re.fullmatch(r"[1-9][0-9]?\.[0-9]{1,2}\.[0-9]{1,3}", item):
            raise ValueError("Invalid version")
    if version in accepted:
        return old
    return ('FT_VERSIONS="' + ' '.join(accepted + [version]) + '"\n').encode()


def atomic(file, data, mode):
    with tempfile.NamedTemporaryFile(dir=file.parent, delete=False) as tmp:
        tmp.write(data)
        tmp.flush()
        os.fchmod(tmp.fileno(), mode)
    os.replace(tmp.name, file)


def switch(link):
    with tempfile.TemporaryDirectory(dir=WEB) as tmp:
        staged = Path(tmp) / "current"
        staged.symlink_to(link)
        staged.replace(CURRENT)


def checked(file, digest):
    body = file.read_bytes()
    if hashlib.sha256(body).hexdigest() != digest:
        raise ValueError("Upload mismatch")
    return body


def extract(archive, folder):
    with tarfile.open(archive) as bundle:
        for item in bundle:
            path = Path(item.name)
            if (path.is_absolute() or ".." in path.parts or not path.parts or
                    (path.parts[0] != "assets" and item.name not in
                     ("index.html", "style.css", "main.js", "guide", "guide/index.html"))):
                raise ValueError("Unexpected website file")
            if item.isdir():
                continue
            if not item.isfile():
                raise ValueError("No links allowed")
            dst = folder / path
            dst.parent.mkdir(parents=True, exist_ok=True)
            with dst.open("xb") as out, bundle.extractfile(item) as data:
                shutil.copyfileobj(data, out)
            dst.chmod(0o644)
    for name in ["index.html", "guide/index.html", "main.js", "style.css"]:
        if not (folder / name).stat().st_size:
            raise ValueError("Incomplete website")


def restart():
    subprocess.run(["systemctl", "restart", "fasttranslate-count.service"], check=True)
    subprocess.run(["curl", "-qfsS", "--retry", "4", "--retry-connrefused", "--retry-delay", "1",
                    "--max-time", "5", "http://127.0.0.1:18759/health"], check=True)


def install(folder, commit, site_sha, feed_sha):
    sys.path.insert(0, str(SERVICE))
    import check

    if not re.fullmatch("[0-9a-f]{40}", commit):
        raise ValueError("Invalid revision")
    archive = folder / "site.tar"
    checked(archive, site_sha)
    new = checked(folder / "v1.json", feed_sha)
    old = FEED.read_bytes()
    current, candidate = map(check.verify, [old, new])
    tag = candidate["tag"]
    if old == new:
        for name in ("index.html", "guide/index.html", "main.js", "style.css"):
            with tarfile.open(archive) as bundle:
                if (CURRENT / name).read_bytes() != bundle.extractfile(name).read():
                    raise ValueError("Existing website differs from this release")
        check.health()
        print("Already activated / 当前版本已启用", tag)
        return
    if (candidate["schema"] != 1 or sorted(candidate["packages"]) != ["android", "mac", "windows"]
            or tag.split("-")[0] != "v" + candidate["version"] or rank(tag) <= rank(current["tag"])):
        raise ValueError("Refusing unexpected, repeated or older feed")
    old_env = ENV.read_bytes()
    new_env = versions(old_env, candidate["version"])
    prev = os.readlink(CURRENT)
    suffix = commit[:12] + "-" + os.urandom(4).hex()
    dest = WEB / "releases" / suffix
    with tempfile.TemporaryDirectory(dir=dest.parent) as temp:
        stage = Path(temp) / "site"
        stage.mkdir(mode=0o755)
        extract(archive, stage)
        home = (stage / "index.html").read_text()
        if tag not in home or any(p["sha256"] not in home for p in candidate["packages"].values()):
            raise ValueError("Feed and website do not match")
        for video in CURRENT.glob("*.mp4"):
            if video.is_file():
                shutil.copy2(video, stage / video.name)
        stage.rename(dest)
    backup = SERVICE / "previous" / suffix
    backup.mkdir(mode=0o700, parents=True)
    (backup / "v1.json").write_bytes(old)
    (backup / "versions").write_bytes(old_env)
    (backup / "current").write_text(prev + "\n")
    env_mode = ENV.stat().st_mode & 0o777
    try:
        if new_env != old_env:
            atomic(ENV, new_env, env_mode)
            restart()
        switch("releases/" + dest.name)
        for path in ("index.html", "guide/index.html"):
            data = subprocess.check_output(["curl", "-qfsS", "--max-time", "8", "--resolve",
                                            check.HOST + ":443:127.0.0.1", "https://" + check.HOST + "/" + path])
            if data != (dest / path).read_bytes():
                raise ValueError("Website verification failed")
        atomic(FEED, new, 0o644)
        served = subprocess.check_output(["curl", "-qfsS", "--max-time", "8", "--resolve",
                                          check.HOST + ":443:127.0.0.1", "https://" + check.HOST + "/updates/v1.json"])
        if served != new:
            raise ValueError("Old or unexpected feed served")
        check.health()
    except BaseException:
        atomic(FEED, old, 0o644)
        switch(prev)
        if new_env != old_env:
            atomic(ENV, old_env, env_mode)
            restart()
        raise
    print("Activated / 已启用", tag, commit)


if __name__ == "__main__":
    import fcntl
    os.umask(0o022)
    with (SERVICE / ".publish.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        install(Path(sys.argv[1]), *sys.argv[2:])
