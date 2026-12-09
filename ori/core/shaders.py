"""Compile Ori's GLSL shaders (ori/qml/shaders/*.frag) to the .qsb files Qt Quick needs.

Qt 6 only loads pre-baked shaders, so the first start after an update bakes them with
`qsb` (it ships with PySide6 as pyside6-qsb, or with Qt as qsb). If qsb can't be found
the .qsb file isn't made, and the QML falls back to the older look.
"""
import logging
import shutil
import subprocess
import sys
from pathlib import Path

log = logging.getLogger("ori")
SHADERS = Path(__file__).resolve().parent.parent / "qml" / "shaders"


def _qsb():
    found = [shutil.which("pyside6-qsb"), shutil.which("qsb"),
             str(Path(sys.executable).parent / "pyside6-qsb")]
    try:
        import PySide6
        base = Path(PySide6.__file__).parent
        found += [str(base / "qsb"), str(base / "Qt" / "libexec" / "qsb"), str(base / "Qt" / "bin" / "qsb")]
    except Exception:
        pass
    found += ["/usr/lib/qt6/bin/qsb", "/usr/lib/qt6/libexec/qsb",
              "/usr/lib/aarch64-linux-gnu/qt6/bin/qsb", "/usr/lib/aarch64-linux-gnu/qt6/libexec/qsb"]
    return next((p for p in found if p and Path(p).is_file()), None)


def compile_all():
    """Returns the shader names that are ready to use (e.g. {"glass"})."""
    ready = set()
    sources = sorted(SHADERS.glob("*.frag")) + sorted(SHADERS.glob("*.vert"))
    qsb = None
    for src in sources:
        out = src.with_name(src.name + ".qsb")
        if out.exists() and out.stat().st_mtime >= src.stat().st_mtime:
            ready.add(src.stem)
            continue
        qsb = qsb or _qsb()
        if not qsb:
            log.warning("can't make %s: qsb not found (sudo apt install qt6-shader-baker)", out.name)
            continue
        try:
            subprocess.run([qsb, "--glsl", "100 es,120,150,300 es", "-o", str(out), str(src)],
                           check=True, capture_output=True, timeout=60)
            ready.add(src.stem)
            log.info("shader ready: %s", out.name)
        except subprocess.CalledProcessError as exc:
            log.warning("shader %s didn't compile: %s", src.name,
                        (exc.stderr or exc.stdout or b"").decode(errors="replace")[-600:])
        except Exception as exc:
            log.warning("shader %s: %s", src.name, exc)
    return ready
