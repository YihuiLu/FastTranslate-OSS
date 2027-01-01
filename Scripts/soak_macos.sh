#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

seconds="${1:-3600}"
if [[ ! "$seconds" =~ ^[1-9][0-9]{0,4}$ ]] || (( seconds > 28800 )); then
  echo "Use 1 to 28800 seconds / 请输入 1 至 28800 秒" >&2
  exit 2
fi

swift build --build-tests
tests="$(swift build --show-bin-path)/FastTranslateTests.xctest"
runner="$(xcrun --find xctest)"
test_id="FastTranslateTests.CaptionConnectionTests/testContinuousFramesThroughRepeatedDisconnects"
mkdir -p build
logs="$(mktemp -d "$PWD/build/meeting-mac.XXXXXXXX")"
echo "Local logs / 本地日志 $logs"
export FT_CAPTION_SOAK_SECONDS="$seconds"
"$runner" -XCTest "$test_id" "$tests" >"$logs/test.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' INT TERM
caffeinate -i -w "$pid" &
(
  while kill -0 "$pid" 2>/dev/null; do
    if sample="$(ps -p "$pid" -o pid=,etime=,rss=,%cpu=)"; then
      printf '%s %s\n' "$(date -u '+%FT%TZ')" "$sample"
    fi
    sleep 15
  done
) >"$logs/samples.tsv" &
sampler=$!
result=0
wait "$pid" || result=$?
kill "$sampler" 2>/dev/null || true
cat "$logs/test.log"
if [ "$result" -ne 0 ]; then exit "$result"; fi
grep -q "Frames / 帧 $((seconds * 10)) " "$logs/test.log"
