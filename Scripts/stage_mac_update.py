"""Stage a local full build for the Mac updater. / 为 Mac 定制更新准备本机完整包。"""
import argparse
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile

import beta


def inspect(app, cert_path):
    if app.is_symlink() or not app.is_dir():
        raise ValueError("Expected an application directory / 需要真实的应用目录")
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    runtime = app / "Contents/Resources/QwenRuntime"
    if info["CFBundleIdentifier"] != "com.local.fasttranslate" or not all(
            (runtime / item).is_file() for item in ("bin/python3.13", "worker.py")):
        raise ValueError("Missing local runtime or unexpected identifier / 本地运行时缺失或应用标识不符")
    subprocess.run(["codesign", "-d", "--extract-certificates=" + str(cert_path), app],
                   check=True, stderr=subprocess.PIPE)
    return info, Path(str(cert_path) + "0").read_bytes()


def stage(source, installed, root, tag, version):
    if not re.fullmatch(r"v" + re.escape(version) + r"(?:-beta\.[1-9][0-9]{0,8})?", tag):
        raise ValueError("Invalid tag / 标签无效")
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    if root.is_symlink() or root.stat().st_uid != os.getuid() or root.stat().st_mode & 0o077:
        raise ValueError("Use a private directory / 请使用仅本人可访问的目录")
    target = root / tag
    if target.is_symlink() or target.exists():
        raise FileExistsError(target)
    with tempfile.TemporaryDirectory(dir=root) as work:
        folder = Path(work) / "full"
        folder.mkdir(mode=0o700)
        dest = folder / "FastTranslate.app"
        old, signer = inspect(installed, Path(work) / "installed")
        subprocess.run(["ditto", source, dest], check=True)
        new, candidate = inspect(dest, Path(work) / "candidate")
        if (not signer or signer != candidate or new.get("FTReleaseTag") != tag
                or new.get("CFBundleShortVersionString") != version
                or int(new["CFBundleVersion"]) <= int(old["CFBundleVersion"])):
            raise ValueError("Refusing another signer, tag or older build / 拒绝签名、标签不符或未递增的构建")
        folder.rename(target)
    return target / "FastTranslate.app"


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("application", type=Path)
    cli.add_argument("--installed", type=Path, default=Path("/Applications/FastTranslate.app"))
    args = cli.parse_args()
    print(stage(args.application, args.installed,
                Path.home() / "Library/Application Support/FastTranslate/Updates",
                beta.release_tag(), beta.versions()[0]))
