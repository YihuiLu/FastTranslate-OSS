import argparse
import array
import json
import math
from pathlib import Path
import random
import subprocess
import tempfile
import wave


def synthesize(text, voice, directory):
    aiff, wav = directory / "clip.aiff", directory / "clip.wav"
    subprocess.run(["say", "-v", voice, "-o", aiff, text], check=True)
    subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@16000", "-c", "1", aiff, wav], check=True)
    with wave.open(str(wav), "rb") as source:
        if source.getparams()[:3] != (1, 2, 16000):
            raise ValueError("Expected mono 16 kHz PCM16")
        samples = array.array("h", source.readframes(source.getnframes()))
    aiff.unlink()
    wav.unlink()
    if len(samples) < 16000 or max(map(abs, samples)) < 200:
        raise ValueError(f"Silent or short speech from {voice}")
    return samples


def rms(samples):
    return math.sqrt(sum(x * x for x in samples) / len(samples))


def mix(samples, seed, snr_db):
    # Approximate fan noise with filtered noise and a low hum. Apply the same gain to both clips.
    # 滤波噪声叠加低频嗡鸣模拟风扇，对原声和混合声使用相同的增益。
    rng = random.Random(seed)
    low = 0.0
    noise = []
    for index in range(len(samples)):
        low = 0.93 * low + rng.uniform(-1, 1)
        noise.append(low + 0.6 * math.sin(2 * math.pi * 100 * index / 16000))
    gain = rms(samples) / (10 ** (snr_db / 20) * rms(noise))
    combined = [x + y * gain for x, y in zip(samples, noise)]
    scale = min(1, 32000 / max(max(map(abs, combined)), max(map(abs, samples))))
    return [array.array("h", (round(x * scale) for x in signal)) for signal in (samples, combined)]


def main():
    cli = argparse.ArgumentParser(description="Generate local paired test clips without accessing a microphone.")
    cli.add_argument("--output", type=Path, default=Path("build/quality/speech"))
    cli.add_argument("--zh", default="Tingting")
    cli.add_argument("--en", default="Samantha")
    args = cli.parse_args()
    voices = {"zh": args.zh, "en": args.en}
    args.output.mkdir(parents=True, exist_ok=True)
    prompts = json.loads((Path(__file__).parent / "v1/speech.json").read_text(encoding="utf-8"))
    manifest = []
    with tempfile.TemporaryDirectory() as work:
        for prompt in prompts:
            lang = prompt["id"][:2]
            voice = voices[lang]
            samples = synthesize(prompt["source"], voice, Path(work))
            for noise, clip in zip(("clean", "office"), mix(samples, prompt["id"], 12)):
                key = prompt["id"] + "-" + noise
                filename = key + ".wav"
                with wave.open(str(args.output / filename), "wb") as f:
                    f.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
                    f.writeframes(clip.tobytes())
                manifest.append(dict(id=key, source=prompt["source"], language=lang, noise=noise,
                                     snr_db=12 if noise == "office" else None, voice=voice,
                                     file=filename, duration_ms=round(len(clip) / 16)))
    (args.output / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
                                                encoding="utf-8")
    print(f"Generated {len(manifest)} clips in {args.output}")


if __name__ == "__main__":
    main()
