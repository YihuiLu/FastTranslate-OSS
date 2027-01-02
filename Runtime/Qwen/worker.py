import contextlib
import json
import struct
import sys

MAX_SAMPLES = 30 * 16_000
MAX_HINT_BYTES = 2048
INPUT = sys.stdin.buffer
OUTPUT = sys.stdout.buffer


def reply(**fields):
    payload = json.dumps(fields, ensure_ascii=False).encode("utf-8")
    OUTPUT.write(struct.pack("<I", len(payload)))
    OUTPUT.write(payload)
    OUTPUT.flush()


def requests():
    while header := INPUT.read(4):
        (length,) = struct.unpack("<I", header)
        if not 2 < length <= 2 + MAX_HINT_BYTES + MAX_SAMPLES * 4:
            raise ValueError("invalid request size")
        request = INPUT.read(length)
        if len(request) != length:
            raise EOFError("incomplete request")
        (hint_length,) = struct.unpack_from("<H", request)
        offset = 2 + hint_length
        audio_size = length - offset
        if hint_length > MAX_HINT_BYTES or audio_size <= 0 or audio_size % 4 or audio_size // 4 > MAX_SAMPLES:
            raise ValueError("invalid audio or hint size")
        yield request[offset:], request[2:offset].decode("utf-8")


def run(checkpoint, language=None):
    with contextlib.redirect_stdout(sys.stderr):
        import mlx.core as mx
        from mlx_audio.stt.utils import load
        import numpy as np

        mx.set_default_device(mx.gpu)
        model = load(checkpoint, strict=True)
        mx.synchronize()
    reply(text="ready")
    for audio, hints in requests():
        prompt = None
        if hints:
            prompt = f"Possible terminology in the audio: {hints}. Transcribe only what the speaker says."
        with contextlib.redirect_stdout(sys.stderr):
            samples = np.frombuffer(audio, dtype="<f4")
            result = model.generate(samples, language=language, system_prompt=prompt, max_tokens=256, verbose=False)
        detected = result.language
        if isinstance(detected, (list, tuple)):
            detected = detected[0] if detected else None
        reply(text=result.text.strip(), language=detected if isinstance(detected, str) else None)


if __name__ == "__main__":
    try:
        run(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else None)
    except Exception as error:
        print(type(error).__name__, file=sys.stderr)
        reply(error="Qwen3-ASR 本地识别进程出错")
        sys.exit(1)
