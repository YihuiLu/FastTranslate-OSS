#!/usr/bin/env python3
"""Sign and notarize a macOS disk image locally. / 在本机完成 macOS 磁盘映像发行签名和公证。"""
import argparse
from dataclasses import dataclass
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
from uuid import UUID

from macos_bundle import inspect

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "build"
PENDING = BUILD / "notary-pending"
READY = BUILD / "notarized"
ENTITLEMENTS = {"com.apple.security.device.audio-input": True}


@dataclass(frozen=True)
class Signing:
    team: str
    identity: str
    profile: str


def require(test, reason):
    if not test:
        raise ValueError(reason)


def run(*command):
    # Never include credentials or notarization service responses in build logs.
    # 构建日志不输出凭据或公证服务返回内容。
    result = subprocess.run(command, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                            umask=0o022 if command[0] == "codesign" else 0o077)
    if result.returncode:
        raise RuntimeError(f"{command[0]} failed (exit {result.returncode})")
    return result.stdout.decode()


def select_identity(listing, team, preferred):
    require(re.fullmatch(r"[A-Z0-9]{10}", team), "Set FT_APPLE_TEAM_ID to your 10-character Team ID")
    matches = re.findall(r'^\s*\d+\)\s+([A-Fa-f0-9]{40})\s+"Developer ID Application: [^"\n]+ \('
                         + team + r'\)"\s*$', listing, re.MULTILINE)
    candidates = {item.upper() for item in matches if not preferred or item.upper() == preferred.upper()}
    require(len(candidates) == 1, "Expected one trusted Developer ID Application identity for this team. "
                                 "If multiple are installed, set FT_APPLE_SIGN_ID to the chosen fingerprint.")
    return candidates.pop()


def preflight():
    for tool in ("notarytool", "stapler", "codesign", "swift"):
        run("xcrun", "--find", tool)
    team = os.getenv("FT_APPLE_TEAM_ID", "")
    fingerprint = select_identity(run("security", "find-identity", "-v", "-p", "codesigning"),
                                  team, os.getenv("FT_APPLE_SIGN_ID", ""))
    profile = os.getenv("FT_NOTARY_PROFILE", "")
    require(profile.strip(), "Set FT_NOTARY_PROFILE to an existing Keychain profile")
    identity = Signing(team, fingerprint, profile)
    history = json.loads(run("xcrun", "notarytool", "history", "--keychain-profile", profile, "--output-format", "json"))
    require(isinstance(history.get("history"), list), "Cannot verify notarization account")
    return identity


def check_details(details, team, runtime):
    fields = set(details.splitlines())
    require(f"TeamIdentifier={team}" in fields and any(line.startswith("Authority=Developer ID Application: ")
            and line.endswith(f"({team})") for line in fields), "Unexpected signer")
    require(any(line.startswith("Timestamp=") and line[10:].strip() != "" and "none" not in line.lower()
                for line in fields), "No secure timestamp")
    if runtime:
        require(re.search(r"flags=0x[0-9a-fA-F]+\([^)]*\bruntime\b", details), "Missing hardened runtime")


def verify_signature(item, signing, runtime=True):
    requirement = 'anchor apple generic and certificate leaf = H"' + signing.identity + '"'
    run("codesign", "--verify", "--strict", "-R=" + requirement, item)
    details = subprocess.check_output(["codesign", "--display", "--verbose=4", item],
                                      stderr=subprocess.STDOUT, text=True)
    check_details(details, signing.team, runtime)


def sign(item, signing, entitlement_file=None, runtime=True):
    options = ["--options", "runtime"] if runtime else []
    if entitlement_file:
        options.extend(["--entitlements", entitlement_file])
    run("codesign", "--force", "--timestamp", "--sign", signing.identity, *options, item)
    verify_signature(item, signing, runtime)


def sign_app(app, signing):
    paths = inspect(app)
    framework = app / "Contents/Frameworks/whisper.framework"
    main = app / "Contents/MacOS/FastTranslate"
    whisper = (framework / "whisper").resolve(strict=True)
    require(whisper in paths, "Expected native Whisper framework")
    # Sign loose native modules first, then their containers. Never deep-sign.
    # 先签独立的原生模块，再签外层框架与应用，避免递归签名。
    for binary in paths:
        if binary not in {main, whisper}:
            sign(binary, signing)
    sign(framework, signing)
    entitlements = app.parent.parent / "audio.plist"
    entitlements.write_bytes(plistlib.dumps(ENTITLEMENTS))
    sign(app, signing, entitlements)
    check_app(app, signing)


def check_app(app, signing):
    verify_signature(app, signing)
    run("codesign", "--verify", "--deep", "--strict", app)
    actual = plistlib.loads(run("codesign", "--display", "--entitlements", "-", "--xml", app).encode())
    require(actual == ENTITLEMENTS, "Unexpected application entitlements")
    for binary in inspect(app):
        verify_signature(binary, signing)


def digest(path):
    sha = hashlib.sha256()
    with path.open("rb") as file:
        for chunk in iter(lambda: file.read(1024 * 1024), b""):
            sha.update(chunk)
    return sha.hexdigest()


def smoke_test(app, version):
    info = run(app / "Contents/MacOS/FastTranslate", "--version")
    require(info.startswith(f"FastTranslate {version} (whisper.cpp "), "Cannot load bundled Whisper")
    runtime = app / "Contents/Resources/QwenRuntime"
    if runtime.exists():
        run(runtime / "bin/python3.13", "-I", "-B", "-c",
            "import mlx.core as mx; from transformers import AutoTokenizer, WhisperFeatureExtractor; "
            "assert mx.sum(mx.arange(4)).item() == 6")


def detach(mount):
    for attempt in range(5):
        try:
            run("hdiutil", "detach", mount)
            return
        except RuntimeError:
            if attempt == 4:
                raise
            time.sleep(2)


def build_image(work, signing):
    image = work / "image"
    image.mkdir()
    image.chmod(0o755)
    name = "FastTranslate.app"
    subprocess.run(["bash", "Scripts/bundle.sh", "--stage", image], cwd=ROOT, check=True, umask=0o022)
    app = image / name
    sign_app(app, signing)
    (image / "Applications").symlink_to("/Applications")
    plist = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    version = plist["CFBundleShortVersionString"]
    require(re.fullmatch(r"\d+(\.\d+){1,3}", version), "Unexpected version")
    smoke_test(app, version)
    dmg = work / f"FastTranslate-macOS-{version}-{os.uname().machine}.dmg"
    run("hdiutil", "create", "-fs", "HFS+", "-format", "UDZO", "-volname",
        f"FastTranslate {version}", "-srcfolder", image, dmg)
    sign(dmg, signing, runtime=False)
    run("hdiutil", "verify", dmg)
    return dmg


def validate_ticket(log, submission, sha):
    require(log.get("jobId", "").lower() == submission and log.get("sha256", "").lower() == sha,
            "Notarization log does not match this submission and disk image")
    require(log.get("status") == "Accepted" and log.get("statusCode") == 0 and not log.get("issues"),
            "Review the private notarization log before release")


def validate_pending(folder, signing):
    receipt = json.loads((folder / "receipt.json").read_text())
    require(receipt["team"] == signing.team and receipt["identity"] == signing.identity,
            "Resume with the original signing identity")
    dmg, = folder.glob("*.dmg")
    require(not dmg.is_symlink() and digest(dmg) == receipt["sha256"], "Pending DMG changed")
    return dmg, receipt["sha256"]


def finish(submission, signing):
    submission = str(UUID(submission))
    folder = PENDING / submission
    dmg, sha = validate_pending(folder, signing)
    verify_signature(dmg, signing, runtime=False)
    profile = ["--keychain-profile", signing.profile]
    result = json.loads(run("xcrun", "notarytool", "wait", submission, *profile, "--timeout", "30m",
                            "--output-format", "json"))
    log_path = folder / "log.json"
    run("xcrun", "notarytool", "log", submission, *profile, log_path)
    require(result.get("status") == "Accepted", "Not accepted. Review the private log in build/notary-pending")
    validate_ticket(json.loads(log_path.read_text()), submission, sha)
    READY.mkdir(parents=True, exist_ok=True)
    destination = READY / submission
    # Staple a fresh copy so interrupted checks can always resume from the submitted bytes.
    # 在副本上装订票据，中断后可用最初提交的文件继续验证。
    with tempfile.TemporaryDirectory(dir=READY) as temp:
        work = Path(temp)
        candidate = work / dmg.name
        shutil.copyfile(dmg, candidate)
        require(digest(candidate) == sha, "Submitted bytes changed")
        run("xcrun", "stapler", "staple", candidate)
        run("xcrun", "stapler", "validate", candidate)
        verify_signature(candidate, signing, runtime=False)
        run("spctl", "--assess", "--type", "open", "--context", "context:primary-signature", candidate)
        run("hdiutil", "verify", candidate)
        mount = Path(tempfile.mkdtemp(dir=folder))
        run("hdiutil", "attach", "-quiet", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount, candidate)
        try:
            app = mount / "FastTranslate.app"
            require(os.readlink(mount / "Applications") == "/Applications", "Unexpected Applications shortcut")
            check_app(app, signing)
            run("spctl", "--assess", "--type", "execute", app)
        finally:
            detach(mount)
            if mount.exists():
                mount.rmdir()
        (work / "SHA256SUMS.txt").write_text(f"{digest(candidate)}  {dmg.name}\n")
        require(not destination.exists(), "Already verified")
        work.rename(destination)
    print(f"Validated locally / 本地验证完成 build/notarized/{submission}/{dmg.name}")


def submit(signing):
    PENDING.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=PENDING) as temp:
        work = Path(temp)
        dmg = build_image(work, signing)
        sha = digest(dmg)
        result = json.loads(run("xcrun", "notarytool", "submit", dmg, "--no-wait", "--keychain-profile",
                                signing.profile, "--output-format", "json"))
        submission = str(UUID(result["id"]))
        folder = PENDING / submission
        folder.mkdir(mode=0o700)
        dmg.rename(folder / dmg.name)
        (folder / "receipt.json").write_text(json.dumps(dict(team=signing.team, identity=signing.identity, sha256=sha)))
    print(f"Resume / 继续验证 python3 Scripts/macos_release.py resume {submission}", flush=True)
    finish(submission, signing)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_subparsers(dest="command", required=True)
    actions.add_parser("preflight")
    actions.add_parser("submit")
    actions.add_parser("resume").add_argument("submission")
    args = parser.parse_args()
    os.umask(0o077)
    try:
        signing = preflight()
        if args.command == "submit":
            submit(signing)
        elif args.command == "resume":
            finish(args.submission, signing)
        else:
            print("Signing identity and profile verified / 签名身份和钥匙串凭据已验证")
    except (OSError, ValueError, KeyError, RuntimeError, subprocess.CalledProcessError, plistlib.InvalidFileException) as exc:
        sys.exit(f"Release blocked / 已中止发行 — {exc}")


if __name__ == "__main__":
    main()
