#!/usr/bin/env python3
"""Check source exports without echoing secret values. / 检查待公开源码，输出中不回显密钥内容。"""
import argparse
import collections
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SENSITIVE_NAME = re.compile(
    r"(^|/)(?:\.env(?:\..+)?|local\.properties|(?:signing|keystore)\.properties|id_(?:rsa|ed25519)|"
    r".+\.(?:pem|key|jks|keystore|pfx|p12|mobileprovision|aac|m4a|wav|apk|aab|ipa|dmg|exe|csv|dpapi|aiff|flac|mp3|mp4|mov|log|db|sqlite3?|zip|tgz|safetensors|gguf|bin|mobileconfig))$", re.I
)
PATTERNS = {
    "github-key": rb"(?<![A-Za-z0-9])(?:gh[ouspr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,})",
    "provider-token": rb"(?<![A-Za-z0-9])(?:sk-[A-Za-z0-9_-]{24,}|AKIA[A-Z0-9]{16})",
    "private-key": rb"-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY-----",
    "personal-path": rb"(?i)(?:/Users/|/home/|[a-z]:[\\]+Users[\\]+)[a-z0-9_-]{2,}[/\\]",
    "bearer-token": rb"(?i)\bBearer\s+[a-z0-9_.=-]{28,}",
    "embedded-credential": rb"(?i)https?://[^/\s:'" + b'"' + rb"]+:[^/\s" + b'"' + rb"]+@",
}
CHECKS = [(tag, re.compile(pattern)) for tag, pattern in PATTERNS.items()]


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT)


def objects(history):
    if history:
        for row in git("rev-list", "--objects", "--all").splitlines():
            oid, _, name = row.partition(b" ")
            yield oid, name.decode(errors="replace") or "[metadata]"
    else:
        for row in git("ls-files", "--stage", "-z").split(b"\0"):
            if row:
                description, path = row.split(b"\t", 1)
                yield description.split()[1], path.decode(errors="replace")


def initial_issues():
    # Only the initial source export must be a single root. Later contributions keep their own authorship.
    # 首次源码快照应只有一个根提交。后续贡献保留各自的作者信息。
    issues = []
    commits = git("rev-list", "--parents", "--all").splitlines()
    if len(commits) != 1 or len(commits[0].split()) != 1 or git("tag", "--list"):
        issues.append("unexpected-history")
    if git("rev-parse", "--is-shallow-repository").strip() != b"false":
        issues.append("shallow-export")
    if git("status", "--porcelain", "--untracked-files=all", "-z"):
        issues.append("dirty-export")
    if not {b"LICENSE", b"NOTICE", b"THIRD_PARTY_NOTICES.md"}.issubset(git("ls-files", "-z").split(b"\0")):
        issues.append("missing-licenses")
    authors = git("log", "--all", "--format=%ae%n%ce").splitlines()
    if len(authors) != 2 or any(not re.fullmatch(rb"[A-Za-z0-9+_-]+@users\.noreply\.github\.com", addr)
                                 for addr in authors):
        issues.append("non-private-email")
    for row in git("ls-files", "--stage", "-z").split(b"\0"):
        if row and row.split()[0] not in {b"100644", b"100755"}:
            issues.append("unexpected-file-type")
            break
    return issues


def scan(history, initial=False):
    issues = collections.Counter()
    if initial:
        for tag in initial_issues():
            issues[tag, b"snapshot", "[metadata]"] += 1
    checked = 0
    with subprocess.Popen(["git", "cat-file", "--batch"], cwd=ROOT,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as process:
        for oid, path in objects(history):
            process.stdin.write(oid + b"\n")
            process.stdin.flush()
            header = process.stdout.readline().split()
            if len(header) != 3:
                raise RuntimeError("missing git object")
            _, kind, size = header
            data = process.stdout.read(int(size))
            if process.stdout.read(1) != b"\n":
                raise RuntimeError("invalid object separator")
            if kind not in {b"blob", b"commit"}:
                continue
            checked += 1
            if SENSITIVE_NAME.search(path):
                issues["restricted-file", oid[:10], "[redacted]"] += 1
            for tag, pattern in CHECKS:
                if pattern.search(data):
                    issues[tag, oid[:10], path if not SENSITIVE_NAME.search(path) else "[redacted]"] += 1
        process.stdin.close()
    if process.returncode:
        raise RuntimeError("git cat-file failed")
    print(f"Checked {checked} objects, {len(issues)} findings. / 已检查 {checked} 个对象，发现 {len(issues)} 项。")
    for tag, oid, path in issues:
        print(tag, oid.decode(), path)
    return int(bool(issues))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--history", action="store_true", help="Scan local Git refs / 检查本机 Git 引用")
    parser.add_argument("--initial-public", action="store_true", help="Verify a new single-commit export / 检查首次公开快照")
    args = parser.parse_args()
    sys.exit(scan(args.history or args.initial_public, args.initial_public))
