#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

if [[ $# -lt 1 || $# -gt 2 || ! "$1" =~ ^emulator-[0-9]+$ ]]; then
    echo "Usage: ./meeting-pilot.sh emulator-PORT [seconds]" >&2
    exit 2
fi
serial="$1"
seconds="${2:-1800}"
if [[ ! "$seconds" =~ ^[1-9][0-9]{1,4}$ ]] || (( seconds > 14400 )); then
    echo "Use 10–14400 seconds. / 请输入 10 至 14400 秒。" >&2
    exit 2
fi

adb_bin="${ANDROID_HOME:+$ANDROID_HOME/platform-tools/}adb"
device() { "$adb_bin" -s "$serial" "$@"; }
if [[ "$(device shell getprop ro.kernel.qemu | tr -d '\r')" != 1 ||
      "$(device shell getprop ro.hardware | tr -d '\r')" != ranchu ||
      "$(device shell getprop sys.boot_completed | tr -d '\r')" != 1 ]]; then
    echo "Use a booted Android Studio emulator. / 请使用已开机的 Android Studio 模拟器。" >&2
    exit 1
fi

app=com.fasttranslate.mobile
packages="$(device shell pm list packages -u | tr -d '\r')"
if ! grep -Fxq 'package:android' <<< "$packages" ||
    grep -Fxq -e "package:$app" -e "package:$app.test" <<< "$packages"; then
    echo "Use a clean emulator without FastTranslate. / 请使用未安装 FastTranslate 的干净模拟器。" >&2
    exit 1
fi

./gradlew assembleDebug assembleDebugAndroidTest
mkdir -p build
logs="$(mktemp -d "$PWD/build/meeting-pilot.XXXXXXXX")"
echo "Pilot logs / 验收日志 $logs"
app_installed=false
test_installed=false
cleanup() {
    if "$test_installed"; then device uninstall "$app.test"; fi
    if "$app_installed"; then device uninstall "$app"; fi
}
trap cleanup EXIT

# Refuse replacement even if another install raced the preflight check.
# 即使检查后同时发生其他安装，也拒绝覆盖。
device install -R -t app/build/outputs/apk/debug/app-debug.apk
app_installed=true
device install -R -t app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk
test_installed=true

phase() {
    local name="$1"
    echo "[$name]"
    device shell am instrument -w -e phase "$name" -e seconds "$seconds" \
        "$app.test/$app.MeetingPilot" | tee "$logs/$name.log"
    grep -Fxq 'INSTRUMENTATION_RESULT: pilot=PASS' "$logs/$name.log"
    grep -Fxq 'INSTRUMENTATION_CODE: -1' "$logs/$name.log"
}
phase demo
phase providers
phase stream
phase late

# A deliberate process death follows the last write. The next process must recover all final rows.
# 最后一次写入后主动中断测试进程，新进程必须恢复所有定稿。
phase seed || true
grep -Fxq 'INSTRUMENTATION_STATUS: seed=READY' "$logs/seed.log"
phase restore
phase meeting
echo "Pilot passed / 验收通过"
