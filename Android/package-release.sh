#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
: "${ANDROID_HOME:?Set ANDROID_HOME}"
: "${FT_ANDROID_KEYSTORE:?Set FT_ANDROID_KEYSTORE}"
: "${FT_ANDROID_PASSWORD_FILE:?Set FT_ANDROID_PASSWORD_FILE}"
: "${FT_ANDROID_ALIAS:?Set FT_ANDROID_ALIAS}"
tools="$ANDROID_HOME/build-tools/${FT_ANDROID_BUILD_TOOLS:-36.0.0}"
if [[ "$#" != 1 || ( "$1" != "--first" && ! -f "$1" ) ]]; then
  echo "Usage: ./package-release.sh PREVIOUS_SIGNED_APK | --first" >&2
  exit 2
fi

./gradlew testReleaseUnitTest lintRelease assembleRelease
unsigned=app/build/outputs/apk/release/app-release-unsigned.apk
mkdir -p build/distribution
stage="$(mktemp -d "$PWD/build/distribution/sign.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
"$tools/apksigner" sign --ks "$FT_ANDROID_KEYSTORE" --ks-key-alias "$FT_ANDROID_ALIAS" \
  --ks-pass "file:$FT_ANDROID_PASSWORD_FILE" --out "$stage/signed.apk" "$unsigned"

inspect() {
  "$tools/apksigner" verify --print-certs "$1" > "$stage/certs"
  "$tools/aapt" dump badging "$1" > "$stage/meta"
  grep -q "^package: name='com.fasttranslate.mobile' " "$stage/meta"
  cert="$(sed -n 's/^Signer #1 certificate SHA-256 digest: //p' "$stage/certs")"
  code="$(sed -n "s/^package: .*versionCode='\\([0-9]*\\)'.*/\\1/p" "$stage/meta")"
  version="$(sed -n "s/^package: .*versionName='\\([0-9.]*\\)'.*/\\1/p" "$stage/meta")"
  [[ -n "$cert" && -n "$code" && -n "$version" ]]
}
inspect "$stage/signed.apk"
if [[ "$1" != --first ]]; then
  new_cert="$cert"
  new_code="$code"
  new_version="$version"
  inspect "$1"
  if [[ "$cert" != "$new_cert" || "$new_code" -le "$code" ]]; then
    echo "Signing certificate mismatch or versionCode did not increase. / 签名不一致或构建号未递增。" >&2
    exit 1
  fi
  version="$new_version"
fi
name="FastTranslate-$version.apk"
mv "$stage/signed.apk" "build/distribution/$name"
cd build/distribution
if command -v shasum >/dev/null; then
  shasum -a 256 "$name" > "$name.sha256"
else
  sha256sum "$name" > "$name.sha256"
fi
cat "$name.sha256"
