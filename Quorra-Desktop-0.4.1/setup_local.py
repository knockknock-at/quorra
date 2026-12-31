"""Prepare a private per-user runtime, leaving existing installations intact."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import venv

def interpreter(env):
    return env / ("Scripts/python.exe" if os.name == "nt" else "bin/python")

def healthy(env):
    py = interpreter(env)
    if not py.is_file() or not (env / "pyvenv.cfg").is_file():
        return False
    probe = "import sys; assert sys.prefix != sys.base_prefix; import pip._vendor.packaging.version; import pip._internal.cli.main"
    try:
        return subprocess.run([str(py), "-I", "-c", probe], capture_output=True).returncode == 0
    except OSError:
        return False

def prepare(root):
    root.mkdir(parents=True, exist_ok=True)
    state = root / "runtime.txt"
    if state.is_file():
        name = state.read_text(encoding="ascii").strip()
        if name.startswith("env-") and name[4:].replace("_","").isalnum() and healthy(root/name):
            return root/name
    print("Creating a fresh local Python environment...", flush=True)
    env = Path(tempfile.mkdtemp(prefix="env-", dir=root))
    venv.create(env, with_pip=True)
    if not healthy(env):
        raise RuntimeError("New environment failed pip check. Check Python installation or endpoint policy.")
    state.write_text(env.name, encoding="ascii")
    return env

def main():
    if sys.version_info[:2] not in ((3,11),(3,12)) or sys.maxsize < 2**32:
        raise RuntimeError("Python 3.11 or 3.12 x64 required.")
    root = Path(os.environ["LOCALAPPDATA"]) / "Quorra" / "VoiceCLI-021"
    env = prepare(root)
    py = str(interpreter(env))
    print("Local pip check OK", flush=True)
    deps = env / "deps.ok"
    if not deps.exists():
        print("Installing dependencies...", flush=True)
        subprocess.run([py, "-I", "-m", "pip", "install", "--only-binary=:all:",
                        "faster-whisper>=1.1,<2", "sounddevice>=0.5,<1", "numpy", "pywinpty", "pywin32"], check=True)
        subprocess.run([py, "-I", "-c", "import faster_whisper, numpy, sounddevice, winpty, win32com.client"], check=True)
        deps.touch()
    flag = env / ("compare.ok" if os.getenv("QUORRA_COMPARE") == "1" else "small.ok")
    if not flag.exists() or not (root / "models").is_dir():
        subprocess.run([py, str(Path(__file__).with_name("speech_local.py")), "--setup"], check=True)
        flag.touch()
    print("Setup OK", flush=True)

if __name__ == "__main__":
    main()
