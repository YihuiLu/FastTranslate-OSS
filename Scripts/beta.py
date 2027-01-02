#!/usr/bin/env python3
"""Assemble and check the exact beta assets. / 汇总并校验公开测试版文件。"""
import argparse
import hashlib
import os
import plistlib
import re
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SUMS = "SHA256SUMS.txt"
APK_CERT = "625600d5ed6d9c1c45bc13f2f2dfb1c3c7f59427cdef45c66e6046095991234d"


def versions(root=ROOT):
    mac = plistlib.loads((root / "Resources/Info.plist").read_bytes())["CFBundleShortVersionString"]
    win = ET.parse(root / "Windows/SelectionProbe/SelectionProbe.csproj").findtext("./PropertyGroup/Version")
    android = (root / "Android/app/build.gradle").read_text()
    version, = re.findall(r"^\s*versionName '([\d.]+)'\s*$", android, re.M)
    code, = re.findall(r"^\s*versionCode ([1-9]\d*)\s*$", android, re.M)
    if not re.fullmatch(r"\d+\.\d+\.\d+", version) or not win == mac == version:
        raise ValueError("Version mismatch across platforms / 三端版本不一致")
    return version, code


def release_tag(root=ROOT):
    version, _ = versions(root)
    mac = plistlib.loads((root / "Resources/Info.plist").read_bytes())["FTReleaseTag"]
    win, = ET.parse(root / "Windows/SelectionProbe/SelectionProbe.csproj").findall(
        ".//AssemblyMetadata[@Include='ReleaseTag']")
    android, = re.findall(r"""^\s*buildConfigField\s+'String',\s*'RELEASE_TAG',\s*'"([^"]+)"'\s*$""",
                          (root / "Android/app/build.gradle").read_text(), re.M)
    if (not re.fullmatch("v" + re.escape(version) + r"(?:-beta\.[1-9][0-9]{0,8})?", mac)
            or mac != win.get("Value") or mac != android):
        raise ValueError("Build tag mismatch / 三端内置发行标签不一致")
    return mac


def notes(root=ROOT):
    message = (root / "Docs/UpdateNotes.txt").read_text(encoding="utf-8").strip()
    if not message or len(message.encode("utf-16-le")) > 1600 or any(
            (ord(ch) < 32 and ch != "\n") or ord(ch) == 127 or 0x202a <= ord(ch) <= 0x202e
            or 0x2066 <= ord(ch) <= 0x2069 for ch in message):
        raise ValueError("Invalid release notes / 更新说明为空、超长或包含控制字符")
    return message


def names(version):
    return [f"FastTranslate-macOS-{version}-arm64.dmg", f"FastTranslate-Setup-{version}-x64.exe",
            f"FastTranslate-Android-{version}.apk", "Install.md"]


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def manifest(folder, version, writing=False):
    expected = names(version)
    files = set(expected)
    if not writing:
        files.add(SUMS)
    if {path.name for path in folder.iterdir()} != files:
        raise ValueError("Unexpected or missing release assets / 发布文件缺失或有多余项")
    for name in files:
        file = folder / name
        if file.is_symlink() or not file.is_file() or not file.stat().st_size:
            raise ValueError("Release assets must be nonempty regular files / 只能使用非空普通文件")
    return "".join(f"{sha256(folder / name)}  {name}\n" for name in expected)


def verify_inputs(folder, version, code):
    dmg, exe, apk, guide = (folder / name for name in names(version))
    with dmg.open("rb") as file:
        file.seek(-512, os.SEEK_END)
        if file.read(4) != b"koly":
            raise ValueError("Invalid DMG trailer")
    with exe.open("rb") as file:
        if file.read(2) != b"MZ":
            raise ValueError("Invalid Windows executable")
        file.seek(0x3c)
        file.seek(int.from_bytes(file.read(4), "little"))
        if file.read(6) != b"PE\x00\x00\x64\x86":
            raise ValueError("Expected x64 Windows executable")
    if guide.read_bytes() != (ROOT / "Docs/Install.md").read_bytes():
        raise ValueError("Unexpected installation guide")
    output = subprocess.check_output(["bash", ROOT / "Android/verify-apk.sh", apk.resolve(), version, code, "signed"],
                                     text=True)
    if f"SHA-256 (certificate) {APK_CERT}" not in output.splitlines():
        raise ValueError("Unexpected APK signer")
    print(output, end="")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["version", "prepare", "verify"])
    parser.add_argument("directory", nargs="?", type=Path)
    parser.add_argument("--tag")
    args = parser.parse_args()
    version, code = versions()
    tag = release_tag()
    notes()
    if args.tag and (args.tag != tag or "-beta." not in tag):
        parser.error("Tag does not match release version")
    if args.action == "version":
        print(version, code)
        return
    if not args.directory:
        parser.error("Missing directory")
    folder = args.directory
    writing = args.action == "prepare"
    content = manifest(folder, version, writing)
    verify_inputs(folder, version, code)
    if writing:
        with (folder / SUMS).open("x", encoding="ascii", newline="\n") as file:
            file.write(content)
    if (folder / SUMS).read_bytes() != content.encode("ascii"):
        raise ValueError("Release checksum mismatch / 校验值不一致")
    print(content, end="")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(f"Release blocked / 发布已中止 — {error}")
