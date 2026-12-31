"""Local Japanese dictation. Never send transcripts from the test path."""
import os
import sys
import time
from pathlib import Path
from functools import lru_cache

RATE = 16000
ROOT = Path(os.environ["LOCALAPPDATA"]) / "Quorra" / "VoiceCLI-021"
os.environ["HF_HUB_DISABLE_TELEMETRY"] = "1"

def names():
    return ("small", "base") if os.getenv("QUORRA_COMPARE") == "1" else ("small",)

def setup():
    from faster_whisper import WhisperModel
    for name in names():
        print("Preparing model:", name, flush=True)
        WhisperModel(name, device="cpu", compute_type="int8", cpu_threads=4,
                     download_root=str(ROOT / "models"))

@lru_cache(maxsize=1)
def model(name):
    from faster_whisper import WhisperModel
    return WhisperModel(name, download_root=str(ROOT / "models"), device="cpu",
                        compute_type="int8", cpu_threads=4, local_files_only=True)

def key():
    import msvcrt
    if not msvcrt.kbhit():
        return None
    k = msvcrt.getwch()
    if k in ("\x00", "\xe0"):
        return {"B":"F8", "D":"F10"}.get(msvcrt.getwch(), "other")
    return {"\x1b":"Esc","\r":"Enter"}.get(k, "other")

def discard_keys():
    while key() is not None:
        pass

def record():
    import sounddevice as sd
    import numpy as np
    from queue import Queue
    q = Queue()
    device = os.getenv("QUORRA_MIC")
    device = int(device) if device else None
    info = sd.query_devices(device, "input")
    print("\nMic:", info["name"], flush=True)
    def collect(data, frames, timing, status):
        q.put((data[:, 0].copy(), bool(status)))
    blocks = []
    with sd.InputStream(device=device, samplerate=RATE, channels=1, dtype="float32",
                        blocksize=800, callback=collect):
        print("REC >> Speak now. F8: stop / Esc: cancel / max 30s", flush=True)
        for _ in range(600):
            block, glitch = q.get(timeout=3)
            if glitch:
                print("Audio interrupted. Try again.")
                return None
            blocks.append(block)
            k = key()
            if k in ("Esc","F10"):
                return None
            if k == "F8":
                break
    audio = np.concatenate(blocks)
    peak = float(np.max(np.abs(audio)))
    print("Input: %.1fs, peak %.1f%%" % (len(audio)/RATE, peak*100))
    if peak >= .99:
        print("Possible clipping. Check microphone volume.")
    if peak < .001 or len(audio) < RATE//4:
        print("Input too quiet or short. Check microphone.")
        return None
    return audio

def decode(engine, audio):
    segments, _ = engine.transcribe(audio, language="ja", task="transcribe",
        beam_size=5, condition_on_previous_text=False, vad_filter=True,
        vad_parameters={"min_silence_duration_ms":700})
    text = "".join(s.text for s in segments)
    return "".join(c for c in text if c.isprintable()).strip()

def recognize(compare=False):
    audio = record()
    if audio is None:
        return ""
    result = ""
    for name in names() if compare else ("small",):
        print("Processing:", name, flush=True)
        start = time.perf_counter()
        engine = model(name)
        loaded = time.perf_counter()
        text = decode(engine, audio)
        print("[%s] load %.2fs / decode %.2fs" % (name, loaded-start, time.perf_counter()-loaded))
        if compare:
            print(text or "(no speech)")
        if name == "small":
            result = text
    return result

def test():
    import sounddevice as sd
    print("TEST ONLY - no shell, no automatic submission")
    for i,d in enumerate(sd.query_devices()):
        if d["max_input_channels"]:
            print(i, d["name"])
    while True:
        print("\nF8: start / F10: quit", flush=True)
        k = key()
        while k not in ("F8","F10"):
            time.sleep(.03)
            k = key()
        if k == "F10":
            break
        recognize(compare=True)
        discard_keys()

if __name__ == "__main__":
    if sys.argv[1:] == ["--setup"]:
        setup()
    else:
        test()
