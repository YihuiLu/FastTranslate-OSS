#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

public_beta=0
if [[ $# == 1 && "$1" == "--public-beta" ]]; then
  public_beta=1
elif [[ $# != 0 ]]; then
  echo "Usage / 用法 bash Scripts/package_macos.sh [--public-beta]" >&2
  exit 2
fi
version="$(plutil -extract CFBundleShortVersionString raw -o - Resources/Info.plist)"
arch="$(uname -m)"
name="FastTranslate-macOS-$version-$arch"
output="$PWD/build"
mkdir -p "$output"
work="$(mktemp -d "$output/disk.XXXXXXXX")"
mount="$work/verify"
mounted=0
detach() {
  local attempt
  for attempt in 1 2 3 4 5; do
    if hdiutil detach -quiet "$mount"; then mounted=0; return 0; fi
    sleep 2
  done
  return 1
}
cleanup() {
  if [ "$mounted" = 1 ]; then detach || return; fi
  rm -rf "$work"
}
trap cleanup EXIT
umask 022
mkdir "$work/image" "$mount"
app="$work/image/FastTranslate.app"
if [ "$public_beta" = 1 ]; then
  test "$arch" = arm64 || { echo "Requires Apple Silicon / 需要 Apple 芯片" >&2; exit 1; }
  output="$output/public-beta"
  mkdir -p "$output"
  bash Scripts/bundle.sh --public-beta "$work/image"
  note="公开测试版使用临时签名，未获 Apple 公证。请先核对下载来源与 SHA-256。支持线上识别与本地 Whisper，不含模型权重或 Qwen 本地运行时。"
else
  bash Scripts/bundle.sh
  ditto -x -k build/FastTranslate.zip "$work/image"
  note="此为本机构建，未做公开发行公证。请核对来源与签名。"
fi
codesign --verify --deep --strict "$app"
cmp Resources/Info.plist "$app/Contents/Info.plist"
ln -s /Applications "$work/image/Applications"
cat > "$work/image/安装说明.txt" <<EOF
FastTranslate $version · $arch
$note

先结束同传、确认记录与草稿已保存，再从菜单栏退出旧版。
将 FastTranslate 拖到 Applications 文件夹，更新时确认替换。
推出磁盘映像，然后从「应用程序」启动。请勿直接从映像运行。
首次使用在「设置 → 服务与模型」配置自己的密钥。
升级后若提示授权，确认请求方和钥匙串项目后再操作。
详细安装教程 https://github.com/YihuiLu/FastTranslate-OSS/blob/main/Docs/Install.md
EOF
hdiutil create -quiet -fs HFS+ -format UDZO -volname "FastTranslate $version" \
  -srcfolder "$work/image" "$work/$name.dmg"
hdiutil verify -quiet "$work/$name.dmg"
hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mount" "$work/$name.dmg"
mounted=1
target="$mount/FastTranslate.app"
codesign --verify --deep --strict "$target"
cmp "$app/Contents/MacOS/FastTranslate" "$target/Contents/MacOS/FastTranslate"
test "$(readlink "$mount/Applications")" = /Applications
if [ "$public_beta" = 1 ]; then
  python3 Scripts/macos_bundle.py verify-beta "$target"
  "$target/Contents/MacOS/FastTranslate" --version | grep -F "FastTranslate $version (whisper.cpp "
fi
detach
mv "$work/$name.dmg" "$output/$name.dmg"
if [ "$public_beta" = 1 ]; then
  (cd "$output" && shasum -a 256 "$name.dmg" > "$name.dmg.sha256" && shasum -a 256 -c "$name.dmg.sha256")
else
  (cd "$output" && shasum -a 256 "$name.dmg" FastTranslate.zip > "$name.sha256" && shasum -a 256 -c "$name.sha256")
fi
echo "Verified / 已验证 $output/$name.dmg"
