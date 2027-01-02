#!/usr/bin/env bash
set -euo pipefail
: "${ANDROID_HOME:?Set ANDROID_HOME}"
if [[ $# != 4 || ! -f "$1" || ! "$2" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || ! "$3" =~ ^[1-9][0-9]*$ || ( "$4" != signed && "$4" != unsigned ) ]]; then
  echo "Usage / 用法: ./verify-apk.sh APK VERSION CODE unsigned|signed" >&2
  exit 2
fi
root="$(cd "$(dirname "$0")" && pwd)"
apk="$1"
tools="$ANDROID_HOME/build-tools/${FT_ANDROID_BUILD_TOOLS:-36.0.0}"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

"$tools/aapt" dump badging "$apk" > "$scratch/meta"
grep -Fq "package: name='com.fasttranslate.mobile' versionCode='$3' versionName='$2' " "$scratch/meta"
grep -Fxq "sdkVersion:'29'" "$scratch/meta"
grep -Fxq "targetSdkVersion:'36'" "$scratch/meta"
grep -Fxq "uses-permission: name='android.permission.REQUEST_INSTALL_PACKAGES'" "$scratch/meta"
if grep -Eq '^application-debuggable|^uses-permission:.*(WRITE_EXTERNAL_STORAGE|READ_EXTERNAL_STORAGE|MANAGE_EXTERNAL_STORAGE|android\.permission\.INSTALL_PACKAGES)' "$scratch/meta"; then
  echo 'Unexpected debug flag or permission / 包含调试标记或非预期权限' >&2
  exit 1
fi
"$tools/zipalign" -c -P 16 4 "$apk"
if [[ "$4" == signed ]]; then
  "$tools/apksigner" verify --verbose --print-certs "$apk" > "$scratch/signer"
  grep -Fxq 'Number of signers: 1' "$scratch/signer"
  grep -Eq '^Verified using v[23] scheme .*: true$' "$scratch/signer"
  sed -n 's/^Signer #1 certificate SHA-256 digest: /SHA-256 (certificate) /p' "$scratch/signer"
elif "$tools/apksigner" verify "$apk" > "$scratch/signer" 2>&1; then
  echo 'Expected unsigned APK / 预期构建产物不应带签名' >&2
  exit 1
fi

python3 - "$root" "$apk" <<'PY'
from pathlib import Path
import re
import sys
import zipfile

root = Path(sys.argv[1])
sys.path.insert(0, str(root.parent / "Scripts"))
from check_public_source import CHECKS

with zipfile.ZipFile(sys.argv[2]) as apk:
    files = apk.namelist()
    if len(files) != len(set(files)) or apk.testzip() or "classes.dex" not in files:
        raise SystemExit("Invalid archive / APK 文件损坏或包含重名项")
    for name in ("LICENSE", "NOTICE", "THIRD_PARTY_NOTICES.md"):
        if apk.read("assets/legal/" + name) != (root.parent / name).read_bytes():
            raise SystemExit("Missing or altered license / 项目许可与源码不符")
    for name in ("BSL-1.0.txt", "MPL-2.0.txt", "NOTICE.txt"):
        path = "assets/third-party/" + name
        if apk.read(path) != (root / "app/src/main" / path).read_bytes():
            raise SystemExit("Missing or altered third-party notice / 第三方声明与源码不符")
    for name in files:
        if re.search(r"(?i)(^|/)(?:\.env.*|.*\.(?:jks|p12|keystore|pass|pem|key|csv|db|wav|apk))$", name):
            raise SystemExit("Unexpected private file / 包含非预期的私有文件")
        data = apk.read(name)
        if name.endswith(".dex") and re.search(rb"Lcom/fasttranslate/mobile/(?:MeetingPilot|SyntheticStream)[;$]", data):
            raise SystemExit("Test code in release / 发行构建包含测试代码")
        for tag, pattern in CHECKS:
            if pattern.search(data):
                raise SystemExit("Review package content / 请复核 APK 内容 " + tag)
PY
echo "APK verified / 安装包校验通过 $2 ($3) $4"
