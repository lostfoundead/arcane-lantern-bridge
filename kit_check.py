"""Arcane Lantern Bridge: is this kit version one the app knows how to drive? Reads the kit's scripts as text; runs none of them.

  kit_check.py --kit <kit folder> --prefix zv --firmware 2.02

The app answers two of the kit's questions for the user (the firmware version typed in its window, then the typed YES
after its own confirmation) and shows any other question to the user as the kit wrote it. A newer kit that drops one of
the two, targets another firmware, drops a command, or asks something the app could not show would go wrong, so the app
only switches to a kit that passes every check here:

  1. the scripts the app runs are there (<prefix>_run.py, <prefix>_apply.py, macos/requirements.txt)
  2. the kit is for the firmware the app expects
  3. <prefix>_apply.py asks for the firmware version once and then for one YES before a write, every question it asks
     is plain text the app can recognise, and <prefix>_run.py asks none
  4. the commands and options the app passes are still there

Prints "@@ step 2" when the firmware matches and "@@ step 3" when the questions and commands match (step 1 is the
download, done by runner.sh). On the first failure prints "@@ FAILED <reason>" and exits 1.
"""
import argparse
import ast
import sys
from pathlib import Path


class Refused(Exception):
    """The kit is not one the app can drive. what: which check said so (files, firmware, questions, commands)."""

    def __init__(self, reason, what):
        super().__init__(reason)
        self.reason, self.what = reason, what


def fail(reason):
    print("@@ FAILED " + reason, flush=True)
    sys.exit(1)


def parse(path):
    try:
        text = path.read_text(encoding="utf8", errors="replace")
        return text, ast.parse(text)
    except SyntaxError as exc:
        raise Refused("the new kit's %s could not be read (%s)." % (path.name, exc.msg), "files")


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


def prompts(node):
    """The texts a prompt can be: a plain string is one text. A plain string with one %s that is filled from a choice
    of two plain strings ("Type YES to %s: " % ("run the read-only check" if ... else "write to the camera's memory"))
    is two. Anything else is ["?"]: it cannot be read ahead of time. (The same function is in kit_modes.py.)"""
    def plain(n):
        return n.value if isinstance(n, ast.Constant) and isinstance(n.value, str) else None
    if node is not None and plain(node) is not None:
        return [plain(node)]
    if isinstance(node, ast.BinOp) and isinstance(node.op, ast.Mod) and plain(node.left) is not None:
        fill = node.right.elts[0] if isinstance(node.right, ast.Tuple) and len(node.right.elts) == 1 else node.right
        if isinstance(fill, ast.IfExp) and plain(fill.body) is not None and plain(fill.orelse) is not None:
            left = plain(node.left)
            if left.count("%") == 1 and left.count("%s") == 1:
                return [left.replace("%s", plain(fill.body)), left.replace("%s", plain(fill.orelse))]
    return ["?"]


def questions(tree):
    """Every text an input(...) prompt can be, in source order ("?" where it cannot be read ahead of time: prompts).
    The app answers YES itself only to a text that says it is the write (write_yes); any other text, a second wording
    of the same prompt included, is shown to the user."""
    found = []
    for node in ast.walk(tree):
        if isinstance(node, ast.Call) and isinstance(node.func, ast.Name) and node.func.id == "input":
            found.append((node.lineno, node.col_offset, prompts(node.args[0] if node.args else None)))
    return [text for _line, _col, texts in sorted(found, key=lambda f: f[:2]) for text in texts]


def write_yes(question):
    """The one question the app answers YES to, after its own confirmation: the typed YES before a write."""
    return "YES" in question and ("write" in question.lower() or "memory" in question.lower())


def scripts(kit, prefix):
    """The two scripts the app runs, each as (path, text, tree). Refused when one of them or the packages list is missing."""
    tools = Path(kit) / "windows" / "tools" / "camera_tests" / "CT6_memory_read_check"
    run_py, apply_py = tools / ("%s_run.py" % prefix), tools / ("%s_apply.py" % prefix)
    for f in (run_py, apply_py, Path(kit) / "macos" / "requirements.txt"):
        if not f.is_file():
            raise Refused("the new kit no longer has %s, which the app runs." % f.name, "files")
    return (run_py,) + parse(run_py), (apply_py,) + parse(apply_py)


def firmware(run, apply):
    """The firmware version the kit says it is for."""
    fw = firmware_of(run[2]) or firmware_of(apply[2])
    if fw is None:
        raise Refused("the new kit does not say which firmware it is for in the way the app reads it.", "firmware")
    return str(fw)


def drives(run, apply):
    """The questions and commands the app relies on. Returns the other questions, which the app would show to the user."""
    asked = questions(apply[2])
    firmware_at = [i for i, q in enumerate(asked) if "firmware" in q.lower()]
    yes_at = [i for i, q in enumerate(asked) if write_yes(q)]
    if len(firmware_at) != 1 or len(yes_at) != 1 or firmware_at[0] > yes_at[0]:
        raise Refused("the new kit no longer asks for the firmware version and then one typed YES, which is how the app confirms a write.", "questions")
    # Any other question goes to the user as the kit wrote it, so the app has to be able to recognise it when it is
    # asked: a plain piece of text that does not end on an empty line.
    if any(q == "?" or not q.split("\n")[-1].strip() for q in asked):
        raise Refused("the new kit asks a question the app cannot read ahead of time, so it could not show it to you.", "questions")
    if questions(run[2]):
        raise Refused("the new kit's check now asks a question the app does not answer.", "questions")
    for (path, text, _tree), needed in ((apply, ("--dry-run", '"apply"', '"putback"')),
                                        (run, ("--firmware-shown", "--go", "--selftest", '"check"'))):
        for word in needed:
            if word not in text and word.replace('"', "'") not in text:
                raise Refused("the new kit's %s no longer has %s, which the app uses." % (path.name, word.strip('"')), "commands")
    return [q.strip() for i, q in enumerate(asked) if i not in (firmware_at[0], yes_at[0])]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--kit", required=True)
    ap.add_argument("--prefix", required=True)
    ap.add_argument("--firmware", required=True)
    a = ap.parse_args()
    try:
        run, apply = scripts(a.kit, a.prefix)
        fw = firmware(run, apply)
        if fw != a.firmware:
            raise Refused("the new kit is for firmware %s, and the app is set up for %s." % (fw, a.firmware), "firmware")
        print("Firmware: %s, as expected." % fw)
        print("@@ step 2", flush=True)
        others = drives(run, apply)
        more = " and %d more that the app will show you (%s)" % (len(others), "; ".join('"%s"' % q for q in others)) if others else ""
        print("Questions: the firmware version, then YES%s. Commands: all there." % more)
        print("@@ step 3", flush=True)
    except Refused as no:
        fail(no.reason)


if __name__ == "__main__":
    main()
