"""Create an authenticated update feed outside the release directory. / 在发布目录外生成签名更新清单。"""
import argparse
import base64
import json
import re
import subprocess
import sys
from pathlib import Path

import beta

sys.path.insert(0, str(beta.ROOT / "Service"))
from check import verify


def packages(folder, version):
    result = {}
    for platform, name in zip(("mac", "windows", "android"), beta.names(version)):
        file = folder / name
        if not 0 < file.stat().st_size <= 200 * 1024 * 1024:
            raise ValueError("Unsupported package size")
        result[platform] = {"size": file.stat().st_size, "sha256": beta.sha256(file)}
    return result


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("directory", type=Path)
    cli.add_argument("--tag", required=True)
    cli.add_argument("--key", type=Path, required=True)
    cli.add_argument("--output", type=Path, required=True)
    args = cli.parse_args()
    key = args.key.resolve(strict=True)
    if beta.ROOT in key.parents or key.stat().st_mode & 0o077:
        cli.error("Keep the signing key private outside the repository / 请将签名密钥保存在仓库外并限制访问权限")
    version, code = beta.versions()
    if not re.fullmatch("v" + re.escape(version) + r"-beta\.[1-9][0-9]*", args.tag):
        cli.error("Unexpected tag")
    folder = args.directory
    if folder.resolve() in args.output.resolve().parents:
        cli.error("Write the feed outside the release directory")
    beta.verify_inputs(folder, version, code)
    if beta.manifest(folder, version).encode() != (folder / beta.SUMS).read_bytes():
        cli.error("Checksum mismatch")
    record = dict(schema=1, version=version, tag=args.tag, packages=packages(folder, version))
    raw = json.dumps(record, separators=(",", ":"), sort_keys=True).encode()
    signature = subprocess.check_output(["openssl", "dgst", "-sha256", "-sign", key], input=raw)
    envelope = json.dumps(dict(payload=base64.b64encode(raw).decode(),
                               signature=base64.b64encode(signature).decode())).encode() + b"\n"
    if verify(envelope) != record:
        raise ValueError("Unexpected signature / 签名核验未通过")
    with args.output.open("xb") as out:
        out.write(envelope)


if __name__ == "__main__":
    main()
