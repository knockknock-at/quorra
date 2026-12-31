import ctypes
import os
import sys

# pythonw has no attached console.
with open(os.devnull, 'w') as sink:
    sys.stdout = sys.stderr = sink
    try:
        if '--settings' in sys.argv:
            from preferences import dialog
            dialog()
        else:
            from desktop import Desktop
            Desktop().run()
    except Exception as exc:
        ctypes.windll.user32.MessageBoxW(None, f'{type(exc).__name__}: {exc}', 'Quorra', 16)
        sys.exit(1)
