#!/usr/bin/env python3
"""Exercise a bundled speech worker using only fixed synthetic audio. / 仅用固定合成音频持续验证随包识别进程。"""
import argparse
import array
import json
import math
import os
from pathlib import Path
import select
import statistics
import struct
import subprocess
import sys
import tempfile
import time
import wave

CASES = [
    ("Samantha", "The battery lasts for eight hours on a single charge.", ("battery", "hour")),
    ("Tingting", "我们明天上午九点开始检查设备。", ("明天", "设备")),
    ("Samantha", "Please check the camera and the microphone before the meeting.", ("camera", "microphone")),
    ("Tingting", "会议结束后，请把记录保存到电脑上。", ("会议", "电脑")),
]


def clip(path, voice, words):
    subprocess.run(["say", "-v", voice, "-o", str(path), "--file-format=WAVE",
                    "--data-format=LEI16@16000", words], check=True)
    with wave.open(str(path), "rb") as audio:
        if (audio.getframerate(), audio.getnchannels(), audio.getsampwidth()) != (16000, 1, 2):
            raise ValueError("unexpected audio format")
        raw = array.array("h", audio.readframes(audio.getnframes()))
    if sys.byteorder != "little":
        raise ValueError("requires a little-endian host")
    payload = b"\0\0" + array.array("f", (value / 32768 for value in raw)).tobytes()
    return struct.pack("<I", len(payload)) + payload, len(raw) / 16000


def reply(output, timeout):
    deadline = time.monotonic() + timeout

    def read(size):
        result = bytearray()
        while len(result) < size:
            if not select.select([output], [], [], max(0, deadline - time.monotonic()))[0]:
                raise TimeoutError("worker reply timed out")
            chunk = os.read(output.fileno(), size - len(result))
            if not chunk:
                raise EOFError("worker disconnected")
            result.extend(chunk)
        return result

    size, = struct.unpack("<I", read(4))
    if not 0 < size <= 100000:
        raise ValueError("invalid reply length")
    record = json.loads(read(size))
    if record.get("error") or not isinstance(record.get("text"), str):
        raise RuntimeError("invalid worker reply")
    return record["text"]


def run(args, fixtures):
    contents = args.app / "Contents"
    runtime = contents / "Resources/QwenRuntime"
    if args.backend == "qwen":
        command = [runtime / "bin/python3.13", "-I", "-B", "-u", runtime / "worker.py", args.model]
    else:
        command = [contents / "MacOS/FastTranslate", "--whisper-metal-worker", args.model]
    if not args.model.exists():
        raise ValueError("local model missing")
    env = dict(PATH="/usr/bin:/bin", HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1", TOKENIZERS_PARALLELISM="false")
    worker = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, env=env)
    durations, memory = [], []
    hits = empty = missed = 0
    audio_seconds = 0
    try:
        if reply(worker.stdout, 35) != "ready":
            raise RuntimeError("worker not ready")
        start = time.monotonic()
        for i in range(args.count):
            index = i % len(CASES)
            payload, length = fixtures[index]
            target = start + i * args.interval
            time.sleep(max(0, target - time.monotonic()))
            before = time.monotonic()
            worker.stdin.write(payload)
            worker.stdin.flush()
            text = reply(worker.stdout, 30).casefold()
            seconds = time.monotonic() - before
            durations.append(seconds)
            empty += int(not text.strip())
            hits += int(all(word in text for word in CASES[index][2]))
            missed += int(time.monotonic() > target + args.interval)
            audio_seconds += length
            if i < 4 or (i + 1) % 12 == 0 or i + 1 == args.count:
                rss = int(subprocess.check_output(["ps", "-p", str(worker.pid), "-o", "rss="]))
                memory.append(rss)
                print(json.dumps(dict(utterances=i + 1, elapsed=round(time.monotonic() - start, 3),
                                      rss_kib=rss, empty=empty, keyword_hits=hits, late=missed)), flush=True)
        time.sleep(max(0, start + args.interval * args.count - time.monotonic()))
        window = min(60, max(1, len(durations) // 4))
        print(json.dumps(dict(backend=args.backend, elapsed=round(time.monotonic() - start, 3),
                              audio_seconds=round(audio_seconds, 2), replies=len(durations), empty=empty,
                              keyword_hits=hits, late=missed, peak_sampled_rss_kib=max(memory),
                              first_median=statistics.median(durations[:window]),
                              last_median=statistics.median(durations[-window:]),
                              p95=sorted(durations)[math.ceil(0.95 * len(durations)) - 1])), flush=True)
    finally:
        worker.stdin.close()
        try:
            worker.wait(timeout=8)
        except subprocess.TimeoutExpired:
            worker.kill()
            worker.wait()
        worker.stdout.close()
    if worker.returncode or empty or not hits:
        raise SystemExit("check failed / 验证失败")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, default=Path("/Applications/FastTranslate.app"))
    parser.add_argument("--backend", choices=["qwen", "whisper"], default="qwen")
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--count", type=int, default=12)
    parser.add_argument("--interval", type=float, default=5)
    options = parser.parse_args()
    if options.count < 1 or not 0 < options.interval <= 60:
        parser.error("invalid count or interval")
    with tempfile.TemporaryDirectory() as folder:
        samples = [clip(Path(folder) / f"{i}.wav", voice, words) for i, (voice, words, _) in enumerate(CASES)]
        run(options, samples)
