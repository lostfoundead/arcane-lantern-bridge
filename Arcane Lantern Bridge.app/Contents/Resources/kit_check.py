"""Arcane Lantern Bridge: is this kit version one the app knows how to drive? Reads the kit's scripts as text; runs none of them.

  kit_check.py --kit <kit folder> --prefix zv --firmware 2.02

The app answers the kit's questions for the user (the firmware version, then a typed YES) and passes it a fixed set of
commands. A newer kit that asks something else, targets another firmware, or drops a command would get the wrong
answers, so the app only switches to a kit that passes every check here:

  1. the scripts the app runs are there (<prefix>_run.py, <prefix>_apply.py, macos/requirements.txt)
  2. the kit is for the firmware the app expects
  3. <prefix>_apply.py asks exactly two questions, the firmware version and then YES, and <prefix>_run.py asks none
  4. the commands and options the app passes are still there

Prints "@@ step 2" when the firmware matches and "@@ step 3" when the questions and commands match (step 1 is the
download, done by runner.sh). On the first failure prints "@@ FAILED <reason>" and exits 1.
"""
import argparse
import ast
import sys
from pathlib import Path


def fail(reason):
    print("@@ FAILED " + reason, flush=True)
    sys.exit(1)


def parse(path):
    try:
        text = path.read_text(encoding="utf8", errors="replace")
        return text, ast.parse(text)
    except SyntaxError as exc:
        fail("the new kit's %s could not be read (%s)." % (path.name, exc.msg))


def firmware_of(tree):
    """The string assigned to FIRMWARE at the top of the file: FIRMWARE = "2.02" or FIRMWARE, MODEL = "2.02", "ZV-E1"."""
    for node in tree.body:
        if not isinstance(node, ast.Assign):
            continue
        for target in node.targets:
            if isinstance(target, ast.Name) and target.id == "FIRMWARE" and isinstance(node.value, ast.Constant):
                return node.value.value
            if isinstance(target, ast.Tuple) and isinstance(node.value, ast.Tuple):
                for name, value in zip(target.elts, node.value.elts):
                    if isinstance(name, ast.Name) and name.id == "FIRMWARE" and isinstance(value, ast.Constant):
                        return value.value
    return None


def questions(tree):
    """Every input(...) call in source order, as its prompt text ("?" when the prompt is not a plain string)."""
    found = []
    for node in ast.walk(tree):
        if isinstance(node, ast.Call) and isinstance(node.func, ast.Name) and node.func.id == "input":
            prompt = node.args[0] if node.args else None
            text = prompt.value if isinstance(prompt, ast.Constant) and isinstance(prompt.value, str) else "?"
            found.append((node.lineno, node.col_offset, text))
    return [text for _line, _col, text in sorted(found)]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--kit", required=True)
    ap.add_argument("--prefix", required=True)
    ap.add_argument("--firmware", required=True)
    a = ap.parse_args()

    kit = Path(a.kit)
    tools = kit / "windows" / "tools" / "camera_tests" / "CT6_memory_read_check"
    run_py, apply_py = tools / ("%s_run.py" % a.prefix), tools / ("%s_apply.py" % a.prefix)
    for f in (run_py, apply_py, kit / "macos" / "requirements.txt"):
        if not f.is_file():
            fail("the new kit no longer has %s, which the app runs." % f.name)

    run_text, run_tree = parse(run_py)
    apply_text, apply_tree = parse(apply_py)

    fw = firmware_of(run_tree) or firmware_of(apply_tree)
    if fw is None:
        fail("the new kit does not say which firmware it is for in the way the app reads it.")
    if str(fw) != a.firmware:
        fail("the new kit is for firmware %s, and the app is set up for %s." % (fw, a.firmware))
    print("Firmware: %s, as expected." % fw)
    print("@@ step 2", flush=True)

    asked = questions(apply_tree)
    ok = len(asked) == 2 and "firmware" in asked[0].lower() and "YES" in asked[1]
    if not ok:
        extra = [q.strip() for q in asked if "firmware" not in q.lower() and "YES" not in q]
        what = 'it now also asks "%s"' % extra[0] if extra else "it asks %d questions, not the two the app answers" % len(asked)
        fail("the new kit asks different questions (%s)." % what)
    if questions(run_tree):
        fail("the new kit's check now asks a question the app does not answer.")
    for text, name, needed in ((apply_text, apply_py.name, ("--dry-run", '"apply"', '"putback"')),
                               (run_text, run_py.name, ("--firmware-shown", "--go", "--selftest", '"check"'))):
        for word in needed:
            if word not in text and word.replace('"', "'") not in text:
                fail("the new kit's %s no longer has %s, which the app uses." % (name, word.strip('"')))
    print("Questions: the firmware version, then YES. Commands: all there.")
    print("@@ step 3", flush=True)


if __name__ == "__main__":
    main()
