"""Evaluate a packaged MLX worker on synthesized samples. / 使用合成样本评测已打包的 MLX 识别进程。"""

import argparse
import array
import json
from pathlib import Path
import struct
import subprocess
import sys
import time
import wave


def read_response(stream):
    header = stream.read(4)
    if len(header) != 4:
        raise RuntimeError("ASR worker stopped")
    size, = struct.unpack("<I", header)
    if not 0 < size <= 1_048_576:
        raise RuntimeError("Invalid ASR response")
    return json.loads(stream.read(size))


def main():
    cli = argparse.ArgumentParser()
    cli.add_argument("--app", type=Path, default=Path("/Applications/FastTranslate.app"))
    cli.add_argument("--model", type=Path, default=Path.home() / "Library/Application Support/FastTranslate/Models/Qwen3-ASR-0.6B-4bit")
    cli.add_argument("--manifest", type=Path, required=True)
    cli.add_argument("--results", type=Path, required=True)
    args = cli.parse_args()
    records = json.loads(args.manifest.read_text(encoding="utf-8"))
    runtime = args.app / "Contents/Resources/QwenRuntime"
    cmd = [runtime / "bin/python3.13", "-I", "-B", runtime / "worker.py", args.model]
    with subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as worker:
        if read_response(worker.stdout).get("text") != "ready":
            raise RuntimeError("ASR failed to load")
        with args.results.open("w", encoding="utf-8") as output:
            for record in records:
                path = (args.manifest.parent / record["file"]).resolve()
                if not path.is_relative_to(args.manifest.parent.resolve()):
                    raise ValueError("Invalid sample location")
                with wave.open(str(path), "rb") as sample:
                    if sample.getparams()[:3] != (1, 2, 16000) or not 0 < sample.getnframes() <= 480000:
                        raise ValueError("Expected mono 16k PCM16 under 30s")
                    samples = array.array("h", sample.readframes(sample.getnframes()))
                if sys.byteorder != "little":
                    samples.byteswap()
                floats = array.array("f", (value / 32768 for value in samples))
                if sys.byteorder != "little":
                    floats.byteswap()
                buf = floats.tobytes()
                start = time.monotonic()
                worker.stdin.write(struct.pack("<IH", len(buf) + 2, 0) + buf)
                worker.stdin.flush()
                reply = read_response(worker.stdout)
                result = dict(id=record["id"], model=args.model.name, output=reply.get("text", ""),
                              latency_ms=round(1000 * (time.monotonic() - start)))
                if "error" in reply:
                    result["error"] = "recognition"
                print(json.dumps(result, ensure_ascii=False), file=output, flush=True)
        worker.stdin.close()
        if worker.wait(timeout=30):
            raise RuntimeError("ASR worker failed")
        print(f"Evaluated {len(records)} recordings")


if __name__ == "__main__":
    main()
