"""The window without a console: double-click this file, and Windows opens it with pythonw,
which runs without the black frame. There is nowhere to print to, so anything the window
raises before it is up surfaces as a message box; see tools/gui.py."""

import sys
import traceback
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent / "tools"))

try:
    import gui
    gui.main()
except Exception:
    try:
        import ctypes
        ctypes.windll.user32.MessageBoxW(None, traceback.format_exc(), "PoB 汉化工具", 0x10)
    except Exception:
        pass
    raise
