#!/usr/bin/env python3
"""Prepare and inspect staged macOS bundles. / 处理和检查暂存的 macOS 应用包。"""
import argparse
import ast
import mmap
from pathlib import Path
import re
import subprocess

MACH = {bytes.fromhex(header) for header in (
    "cffaedfe", "feedfacf", "cefaedfe", "feedface", "cafebabe", "cafebabf", "bebafeca", "bfbafeca"
)}
HOME_PATH = re.compile(rb"/Users/(?!Shared/)[^/\x00\s]{1,128}/")


def relocate(runtime):
    # Edit only the staged copy. Resolve the prefix at import, even after moving the app.
    # 只改暂存副本。在导入时计算路径，确保移动应用后仍可用。
    library = runtime / "lib/libpython3.13.dylib"
    subprocess.run(["install_name_tool", "-id", "@rpath/" + library.name, library], check=True)
    config, = (runtime / "lib/python3.13").glob("_sysconfigdata*.py")
    source = config.read_text()
    stmt, = ast.parse(source).body
    if not isinstance(stmt, ast.Assign) or stmt.targets[0].id != "build_time_vars":
        raise ValueError("unexpected Python configuration")
    prefix = ast.literal_eval(stmt.value)["prefix"]
    if not Path(prefix).is_absolute() or prefix == "/" or prefix not in source:
        raise ValueError("unexpected Python prefix")
    config.write_text(source.replace(prefix, "@FT_PREFIX@") + """
import sys as _ft_sys
build_time_vars = {
    k: v.replace("@FT_PREFIX@", _ft_sys.base_prefix) if isinstance(v, str) else v
    for k, v in build_time_vars.items()
}
""")


def inspect(app):
    root = app.resolve(strict=True)
    binaries = []
    local = str(Path.home()).encode() + b"/"
    for path in [root, *sorted(root.rglob("*"))]:
        if path.is_symlink():
            if root not in path.resolve(strict=True).parents:
                raise ValueError("external bundle symlink")
            continue
        mode = path.stat().st_mode
        required = 0o005 if path.is_dir() or mode & 0o100 else 0o004
        if mode & required != required or mode & 0o022:
            raise ValueError(f"unsafe bundle permissions in {path.relative_to(root)}")
        if not path.is_file() or path.stat().st_size == 0:
            continue
        with path.open("rb") as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as data:
            # Upstream wheels and frameworks may reference vendor CI paths. Always reject this build account.
            # 上游组件可能保留其构建机路径。所有文件都要排查当前构建账户路径。
            vendor = ("site-packages" in path.parts or "whisper.framework" in path.parts)
            # Only the original Whisper framework may contain the upstream build prefix.
            # 仅允许原始 Whisper 框架保留明确的上游构建前缀。
            prefix = str(Path("/") / "Users" / "runner" / "work" / "whisper.cpp" / "whisper.cpp").encode() + b"/"
            upstream = path.relative_to(root).as_posix() == "Contents/Frameworks/whisper.framework/Versions/A/whisper"
            offset = data.find(local)
            while offset >= 0:
                if not upstream or data[offset:offset + len(prefix)] != prefix:
                    raise ValueError(f"private build path in {path.relative_to(root)}")
                offset = data.find(local, offset + len(local))
            if not vendor and HOME_PATH.search(data):
                raise ValueError(f"private build path in {path.relative_to(root)}")
            if data[:4] in MACH:
                binaries.append(path)
    if root / "Contents/MacOS/FastTranslate" not in binaries:
        raise ValueError("missing main executable")
    return binaries


def verify_beta(app):
    app = app.resolve(strict=True)
    source = Path(__file__).resolve().parents[1]
    files = inspect(app)
    framework = app / "Contents/Frameworks/whisper.framework"
    if set(files) != {app / "Contents/MacOS/FastTranslate", (framework / "whisper").resolve(strict=True)}:
        raise ValueError("unexpected native code in public beta")
    for item in (app, framework):
        signature = subprocess.check_output(["codesign", "-dv", "--verbose=4", item],
                                            stderr=subprocess.STDOUT, text=True)
        if "Signature=adhoc" not in signature.splitlines() or "Authority=" in signature:
            raise ValueError("expected an ad hoc beta signature")
    resources = app / "Contents/Resources"
    allowed = {"LICENSE", "NOTICE", "THIRD_PARTY_NOTICES.md", "AppIcon.icns", "TranslationCases.json", "ThirdParty"}
    if {path.name for path in resources.iterdir()} != allowed:
        raise ValueError("unexpected public beta resources")
    original = source / "Resources/ThirdParty"
    expected = {file.name: file.read_bytes() for file in original.iterdir() if file.is_file()}
    actual = {file.name: file.read_bytes() for file in (resources / "ThirdParty").iterdir()}
    if expected != actual or not {"whisper.cpp-LICENSE.txt", "YaRN-LICENSE.txt"} <= set(actual):
        raise ValueError("third-party notices mismatch")
    for name in ("LICENSE", "NOTICE", "THIRD_PARTY_NOTICES.md"):
        if (resources / name).read_bytes() != (source / name).read_bytes():
            raise ValueError("missing or modified distribution notice")
    if (app / "Contents/Info.plist").read_bytes() != (source / "Resources/Info.plist").read_bytes():
        raise ValueError("wrong bundle version")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=["relocate", "inspect", "verify-beta"])
    parser.add_argument("path", type=Path)
    args = parser.parse_args()
    if args.command == "relocate":
        relocate(args.path)
    elif args.command == "verify-beta":
        verify_beta(args.path)
    else:
        print(f"Mach-O files / 原生代码文件 {len(inspect(args.path))}")
