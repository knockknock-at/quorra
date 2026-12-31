"""Local Japanese dictation. Never send transcripts from the test path."""
import os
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

def decode(engine, audio):
    segments, _ = engine.transcribe(audio, language="ja", task="transcribe",
        beam_size=5, condition_on_previous_text=False, vad_filter=True,
        vad_parameters={"min_silence_duration_ms":700})
    text = "".join(s.text for s in segments)
    return "".join(c for c in text if c.isprintable()).strip()


if __name__ == "__main__":
    setup()
