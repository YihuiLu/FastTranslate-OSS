#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash Scripts/bundle.sh
version="$(plutil -extract CFBundleShortVersionString raw -o - Resources/Info.plist)"
arch="$(uname -m)"
name="FastTranslate-macOS-$version-$arch"
work="$(mktemp -d "$PWD/build/disk.XXXXXXXX")"
mount="$work/verify"
mounted=0
cleanup() {
  if [ "$mounted" = 1 ]; then hdiutil detach "$mount" -quiet || return; fi
  rm -rf "$work"
}
trap cleanup EXIT

mkdir "$work/image" "$mount"
ditto -x -k build/FastTranslate.zip "$work/image"
app="$work/image/FastTranslate.app"
codesign --verify --deep --strict "$app"
cmp Resources/Info.plist "$app/Contents/Info.plist"
ln -s /Applications "$work/image/Applications"
cat > "$work/image/安装说明.txt" <<EOF
FastTranslate $version · $arch

先结束同传、确认记录与草稿已保存，再从菜单栏退出旧版。
将 FastTranslate 拖到 Applications 文件夹，更新时确认替换。
推出磁盘映像，然后从「应用程序」启动。请勿直接从映像运行。
首次使用在「设置 → 服务与模型」配置自己的密钥。
升级后若提示授权，确认请求方和钥匙串项目后再操作。
此为内部构建，未做公开发行公证。请核对来源与签名。
EOF
hdiutil create -quiet -fs HFS+ -format UDZO -volname "FastTranslate $version" \
  -srcfolder "$work/image" "$work/$name.dmg"
hdiutil verify -quiet "$work/$name.dmg"
hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mount" "$work/$name.dmg"
mounted=1
codesign --verify --deep --strict "$mount/FastTranslate.app"
cmp "$app/Contents/MacOS/FastTranslate" "$mount/FastTranslate.app/Contents/MacOS/FastTranslate"
test "$(readlink "$mount/Applications")" = /Applications
hdiutil detach -quiet "$mount"
mounted=0
mv "$work/$name.dmg" "build/$name.dmg"
(cd build && shasum -a 256 "$name.dmg" FastTranslate.zip > "$name.sha256" && shasum -a 256 -c "$name.sha256")
echo "Verified / 已验证 build/$name.dmg"
