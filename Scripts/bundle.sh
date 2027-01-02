#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

stage=""
public_beta=0
if [ "$#" -eq 2 ] && { [ "$1" = "--stage" ] || [ "$1" = "--public-beta" ]; } && [ -d "$2" ] && [ ! -e "$2/FastTranslate.app" ]; then
  stage="$2"
  if [ "$1" = "--public-beta" ]; then public_beta=1; fi
elif [ "$#" -ne 0 ]; then
  echo "Usage / 用法 bash Scripts/bundle.sh [--stage DIRECTORY | --public-beta DIRECTORY]" >&2
  exit 2
fi

if [ ! -f Resources/AppIcon.icns ]; then
  swift Scripts/make_icon.swift
fi

swift build -c release -Xswiftc -debug-prefix-map -Xswiftc "$PWD=." -Xswiftc -file-prefix-map -Xswiftc "$PWD=."

mkdir -p build
staging="$(mktemp -d "$PWD/build/.bundle.XXXXXX")"
APP="$staging/FastTranslate.app"
lsregister="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
cleanup() {
  if [ -x "$lsregister" ] && [ -d "$APP" ]; then
    "$lsregister" -u "$APP" >/dev/null 2>&1 || true
  fi
  rm -rf "$staging"
}
trap cleanup EXIT
umask 022

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$(swift build -c release --show-bin-path)/FastTranslate" "$APP/Contents/MacOS/FastTranslate"
strip -S -x "$APP/Contents/MacOS/FastTranslate"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Quality/v1/cases.json "$APP/Contents/Resources/TranslationCases.json"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/ThirdParty "$APP/Contents/Resources/"
cp LICENSE NOTICE THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/"
WHISPER_FRAMEWORK=$(find .build/artifacts -path '*/WhisperFramework/whisper.xcframework/macos-arm64_x86_64/whisper.framework' -type d -print -quit)
if [ -z "$WHISPER_FRAMEWORK" ]; then
  echo "Could not locate the macOS Whisper framework after building." >&2
  exit 1
fi
cp -R "$WHISPER_FRAMEWORK" "$APP/Contents/Frameworks/"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/FastTranslate"

identity="-"
if [ -z "$stage" ] && security find-certificate -c "AITranslate Code Signing" >/dev/null 2>&1; then
  identity="AITranslate Code Signing"
fi
IFS=. read -r macos_major macos_minor _ <<< "$(sw_vers -productVersion)"
if [ "$public_beta" = 0 ] && [ "$(uname -m)" = arm64 ] && (( macos_major > 26 || (macos_major == 26 && macos_minor >= 2) )); then
  bash Scripts/bundle_qwen_runtime.sh "$APP" "$identity"
fi
# The wheel cache is private. Only the staged application must be readable by other accounts.
# 依赖缓存保持私有，仅将暂存应用的文件权限调整为可供其他账户读取。
chmod -R a+rX,go-w "$APP"
codesign --force --sign "$identity" "$APP/Contents/Frameworks/whisper.framework"
codesign --force --sign "$identity" "$APP"

codesign --verify --deep --strict "$APP"
python3 Scripts/macos_bundle.py inspect "$APP"
"$APP/Contents/MacOS/FastTranslate" --version
if [ -n "$stage" ]; then
  mv "$APP" "$stage/"
  exit 0
fi
ditto -c -k --sequesterRsrc --keepParent "$APP" "$staging/FastTranslate.zip"
mv "$staging/FastTranslate.zip" build/FastTranslate.zip
echo "Built: build/FastTranslate.zip"
