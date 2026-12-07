"""Arcane Lantern Bridge: a first look at a kit the app does not list yet. Reads the kit's files as text; runs none.

  kit_probe.py --kit <kit folder> --id a7s --out <probe.json>

The app finds a new "<id>-open-gate-test" repository on the kit author's GitHub, fetches its launchers and scripts
(runner.sh probe) and asks here whether it is a kit the app can drive: the checks a kit update has to pass
(kit_check.py), with the script names and the firmware read from the kit itself, plus a main launcher the app can read
(kit_modes.py). Writes one JSON object:

  {"id", "ok", "why", "name", "prefix", "firmware", "commit", "untested"}

ok false comes with why: a short reason in plain words, shown in the app after "Not ready for the app:". untested:
the kit's main launcher says its author has not tried it on the camera. Nothing here talks to a camera.
"""
import argparse
import importlib.util
import json
import re
import subprocess
import sys
from pathlib import Path

NO_MAC = "this kit has no Mac files yet."
DIFFERENT = "this kit is built differently from the kits the app runs."
QUESTIONS = "this kit asks its questions in a way the app's safety check does not accept."
NO_MAIN = "this kit has no main launcher the app can read yet."
NAMED = re.compile(r"^#\s*([^:()]{1,40}?)\s*\(firmware [0-9.]+\)")
ROMAN = re.compile(r"^(.+?)(iii|ii|iv|v)$")


def sibling(name):
    """kit_check.py and kit_modes.py sit beside this file (python3 -I does not look there by itself)."""
    spec = importlib.util.spec_from_file_location(name, Path(__file__).with_name(name + ".py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def name_from_id(ident):
    """A readable name from the repository's own: a7s is A7S, a7iv is A7 IV, zve10ii is ZV-E10 II."""
    m = ROMAN.match(ident)
    base, roman = (m.group(1), m.group(2)) if m and re.search(r"\d", m.group(1)) else (ident, "")
    base = base.upper()
    if base.startswith("ZVE"):
        base = "ZV-E" + base[3:]
    return base + (" " + roman.upper() if roman else "")


def look(kit, ident):
    kit_check, kit_modes = sibling("kit_check"), sibling("kit_modes")
    try:
        head = subprocess.run(["/usr/bin/git", "-C", str(kit), "rev-parse", "HEAD"], capture_output=True, text=True, timeout=30).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        head = ""
    out = {"id": ident, "ok": False, "why": None, "name": name_from_id(ident), "prefix": None, "firmware": None,
           "commit": head if re.match(r"^[0-9a-f]{40}$", head) else None, "untested": False}
    macos = kit / "macos"
    if not (macos / "requirements.txt").is_file() or not list(macos.glob("*.command")):
        out["why"] = NO_MAC
        return out
    tools = kit / "windows" / "tools" / "camera_tests" / "CT6_memory_read_check"
    pairs = sorted(p.name[:-len("_apply.py")] for p in tools.glob("*_apply.py") if (tools / (p.name[:-len("_apply.py")] + "_run.py")).is_file())
    if len(pairs) != 1 or not re.match(r"^[a-z0-9]{1,12}$", pairs[0]):
        out["why"] = DIFFERENT
        return out
    prefix = pairs[0]
    try:
        run, apply = kit_check.scripts(kit, prefix)
        firmware = kit_check.firmware(run, apply)
        kit_check.drives(run, apply)
    except kit_check.Refused as no:
        out["why"] = QUESTIONS if no.what == "questions" else DIFFERENT
        return out
    if not re.match(r"^[0-9]{1,2}(\.[0-9]{1,2}){1,2}$", firmware):
        out["why"] = DIFFERENT
        return out
    main = macos / "open_gate_apply.command"
    read = kit_modes.launcher(main, kit_modes.reads_launcher_name(kit)) if main.is_file() else None
    if not read or read[1] != ["apply"]:
        out["why"] = NO_MAIN
        return out
    for line in main.read_text(encoding="utf8", errors="replace").splitlines():
        m = NAMED.match(line.strip())
        if m and re.match(r"^[A-Za-z0-9][A-Za-z0-9 .-]{0,23}$", m.group(1)):
            out["name"] = m.group(1)
            break
    out.update(ok=True, prefix=prefix, firmware=firmware, untested=bool(read[2]))
    if out["commit"] is None:
        out.update(ok=False, why=DIFFERENT)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--kit", required=True)
    ap.add_argument("--id", required=True)
    ap.add_argument("--out")
    a = ap.parse_args()
    if not re.match(r"^[a-z0-9]{2,12}$", a.id):
        sys.exit("not a kit's name: %s" % a.id)
    result = look(Path(a.kit), a.id)
    text = json.dumps(result, ensure_ascii=False)
    print(text)
    if a.out:
        out = Path(a.out)
        tmp = out.with_suffix(".tmp")
        tmp.write_text(text, encoding="utf8")
        tmp.replace(out)


if __name__ == "__main__":
    main()
