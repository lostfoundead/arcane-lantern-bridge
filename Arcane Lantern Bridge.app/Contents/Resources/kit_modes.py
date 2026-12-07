"""Arcane Lantern Bridge: which modes does this kit offer? Reads the kit's own Mac launchers and writes a list the app shows.

  kit_modes.py --kit <kit folder> --prefix zv --out <modes.json> [--python <the kit's Python>] [--list]

Every kit ships one launcher per mode in macos/ (open_gate_apply.command, open_gate_apply_4224x2816.command, ...). A
launcher the app can offer goes to its own folder and hands one command to the kit's runner:

    cd "$(dirname "$0")" || exit 1
    exec "$PWD/run.sh" apply <command> [--options] "$@"

Around those two lines it may also set the kit's version, name the Terminal window, print a line of plain text and
pass the runner's exit status on, in the ways the kits have done so far (the A7R V, A9 III and ZV-E10 II kits of
29 Nov 2026, the FX2 kits of 30 Nov 2026):

    VERSION="0.2"
    printf '<the escape code that names the Terminal window>' "<name> - kit $VERSION"
    echo "==== <name>, kit $VERSION: ... ===="
    "$PWD/run.sh" apply <command> [--options] "$@"      (without exec, then:)
    rc=$?
    echo "(<name>, kit $VERSION, finished)"
    exit $rc

Anything else (a launcher with its own logic, one that goes through the read-only runner, a check) is left out. For each
mode this records the kit author's own one-line description, the date the launcher was added (from the kit's history),
its matching put back when the kit names one, and whether the mode's own practice run (--dry-run, no camera) passes.
A launcher whose comments say "UNTESTED ON A <camera>" is a mode that has not run on a camera; when the main launcher
says so, the list as a whole is marked untested. A mode the kit describes as going on together with an open-gate mode
is marked as an add-on (see tell_addon in main), with the kit author's own name for it. Nothing here talks to a camera, and the launchers themselves are only
read, never run.

--list prints the modes without practice runs or writing a file (for looking at a kit by hand).
"""
import argparse
import ast
import concurrent.futures
import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path

SCANNER = 7                                     # raise when what is written changes: the app then scans again
EXEC = re.compile(r'^exec\s+"\$PWD/run\.sh"\s+(.*?)\s*"\$@"$')
RUN = re.compile(r'^"\$PWD/run\.sh"\s+(.*?)\s*"\$@"$')
CD = 'cd "$(dirname "$0")" || exit 1'
# The other lines a plain launcher may have. What they print is plain text: the kit's version is the only thing filled in.
VERSION = re.compile(r'^VERSION="[0-9A-Za-z.]{1,12}"$')
SAYS = r'"(?:[^"`\\$]|\$VERSION)*"'
WINDOW_TITLE = re.compile(r"^printf '\\033\]0;%s\\007' " + SAYS + "$")
ECHO = re.compile("^echo " + SAYS + "$")
# A launcher may also name itself and the kit's version for the kit's own run.sh, which prints them when its window
# closes. The app runs the kit's script itself and does not set them: so not when a script of the kit reads them.
EXPORT = re.compile("^export KIT_LAUNCHER=" + SAYS + " KIT_VERSION=" + SAYS + "$")
READS_EXPORT = re.compile(r"""(?:environ|getenv)[^\n]{0,40}["']KIT_(?:LAUNCHER|VERSION)["']""")
LICENCE = re.compile(r"^SPDX-License-Identifier:")
UNTESTED = re.compile(r"\bUNTESTED ON AN? \S")
WORD = re.compile(r"^[a-z0-9][a-z0-9-]*$")
FLAG = re.compile(r"^--[a-z0-9][a-z0-9-]*$")
SIZE = re.compile(r"^(\d{3,4})x(\d{3,4})$")
SAID_SIZE = re.compile(r"(\d{4})x(\d{4}) (?:output|file|open gate)")
CAMERA = re.compile(r"^[^:()]{1,40}\(firmware [0-9.]+\):\s*")
NOT_RUN = re.compile(r"not (?:yet )?run\b", re.I)
PUT_BACK_WITH = re.compile(r"Put back with ([a-z0-9_]+)")
TOGGLES = ("--no-screen", "--no-meta")          # the two options the app's More menu switches
NOISE = {"open", "gate", "apply", "putback", "test"}
PLAN = re.compile(r"^\s*\d+\.\s+(\S+)\s.*\(library ([0-9a-f]{8,})\.\.\.\)\s*$", re.M)
STEP = re.compile(r"^\s*\d+\.\s+\S+", re.M)
# An add-on: a mode the kit's author describes as going on together with an open-gate mode.
GOES_WITH = re.compile(r"together with open gate|independent of the open-gate states?|apply an open-gate state first", re.I)
OPTION_NAMED = re.compile(r"use (?:that launcher's|the) (--[a-z0-9][a-z0-9-]*) option", re.I)
OPTION = re.compile(r'add_argument\(\s*"(--[a-z0-9][a-z0-9-]*)"')
NAME = re.compile(r"^[A-Za-z0-9][A-Za-z0-9 +×.,:()/-]{2,59}$")


def reads_launcher_name(kit):
    """True when a script of the kit reads what a launcher exports for run.sh (KIT_LAUNCHER, KIT_VERSION) from the
    environment. Then the launcher's run and the app's own run of the same script would not be the same thing."""
    for path in sorted((Path(kit) / "windows" / "tools").rglob("*.py")):
        try:
            if READS_EXPORT.search(path.read_text(encoding="utf8", errors="replace")):
                return True
        except OSError:
            return True
    return False


def launcher(path, env_read=False):
    """(description, [command, option, ...], untested, notes) for a launcher of the plain kind, else None.
    untested: its comments say the kit's author has not tried it on the camera. notes: all of its comments.
    env_read: a script of the kit reads what launchers export (reads_launcher_name), so one that exports is not plain."""
    said, code, untested, notes = "", [], False, []
    for line in path.read_text(encoding="utf8", errors="replace").splitlines():
        line = line.strip()
        if line.startswith("#!") or not line:
            continue
        if line.startswith("#"):
            if LICENCE.match(line.lstrip("#").strip()):     # the licence line some kits put first: not what the launcher does
                continue
            untested = untested or bool(UNTESTED.search(line))
            notes.append(line.lstrip("#").strip())
            if not said and not code:
                said = line.lstrip("#").strip()
            continue
        code.append(line)
    # Exactly one line that goes to the launcher's folder, then exactly one that runs the kit. Before the run line only
    # lines that set the version, print plain text, or (once) name the launcher for run.sh; after it (when it is not an
    # exec) only the exit status passed on.
    runs = [i for i, line in enumerate(code) if EXEC.match(line) or RUN.match(line)]
    if len(runs) != 1 or code.count(CD) != 1 or code.index(CD) > runs[0]:
        return None
    at = runs[0]
    exports = sum(1 for line in code[:at] if EXPORT.match(line))
    if exports > 1 or (exports and env_read):
        return None
    if not all(line == CD or VERSION.match(line) or WINDOW_TITLE.match(line) or ECHO.match(line) or EXPORT.match(line)
               for line in code[:at]):
        return None
    m = EXEC.match(code[at])
    if m:
        if code[at + 1:]:
            return None
    else:
        m = RUN.match(code[at])
        if not all(line in ("rc=$?", "exit $rc") or ECHO.match(line) for line in code[at + 1:]):
            return None
    words = m.group(1).split()
    if len(words) < 2 or words[0] != "apply" or not WORD.match(words[1]) or not all(FLAG.match(w) for w in words[2:]):
        return None
    return CAMERA.sub("", said), words[1:], untested, " ".join(notes)


def tokens(name):
    return frozenset(t for t in name.split("_") if t not in NOISE)


def unit(token):
    """A token that says a fact of its own, written out: "pal25" is "PAL 25p", "300mbps" is "300 Mbps". Else None."""
    m = re.match(r"^(pal|ntsc)(\d+)?$", token)
    if m:
        return m.group(1).upper() + (" %sp" % m.group(2) if m.group(2) else "")
    m = re.match(r"^(\d+)mbps$", token)
    if m:
        return "%s Mbps" % m.group(1)
    return None


def pretty(token):
    m = SIZE.match(token)
    if m:
        return "%s × %s" % m.groups()
    return {"57": "5.7K", "57k": "5.7K", "si": "S-I", "pal": "PAL", "ntsc": "NTSC", "xavc": "XAVC", "3x2": "3:2",
            "cardspeed": "card speed"}.get(token, token)


def title_of(name, said):
    """(title, width, height): the size first when the launcher's name or description gives one, then what else differs."""
    parts = [t for t in name.split("_") if t not in ("apply",)]
    if parts[:2] == ["open", "gate"]:
        parts = parts[2:]
    if "test" in parts:
        parts.remove("test")
        parts.append("test")
    size = next((SIZE.match(t).groups() for t in parts if SIZE.match(t)), None)
    if size is None:
        m = SAID_SIZE.search(said)
        size = m.groups() if m else None
    # With the size shown, "5.7K" would only say it twice. Facts of their own (PAL 25p, 300 Mbps) each stand alone,
    # after the size; the words that are left read as one phrase.
    left = [t for t in parts if not SIZE.match(t) and not (size and t in ("57", "57k"))]
    rest = " ".join(pretty(t) for t in left if unit(t) is None)
    bits = (["%s × %s" % size] if size else []) + [unit(t) for t in left if unit(t)] + ([rest] if rest else [])
    title = " · ".join(bits)
    title = title[:1].upper() + title[1:]
    return title, (int(size[0]) if size else None), (int(size[1]) if size else None)


def added(kit, name):
    """The date the launcher first appeared in the kit's history (ISO 8601), or None when the history is not there."""
    try:
        out = subprocess.run(["/usr/bin/git", "-C", str(kit), "log", "--no-renames", "--diff-filter=A", "--format=%cI",
                              "--", "macos/%s.command" % name], capture_output=True, text=True, timeout=30,
                             env=dict(os.environ, GIT_TERMINAL_PROMPT="0")).stdout.split()
    except (OSError, subprocess.SubprocessError):
        return None
    return out[-1] if out else None


def prompts(node):
    """The texts a prompt can be: a plain string is one text. A plain string with one %s that is filled from a choice
    of two plain strings ("Type YES to %s: " % ("run the read-only check" if ... else "write to the camera's memory"))
    is two. Anything else is ["?"]: it cannot be read ahead of time. (The same function is in kit_check.py.)"""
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


def questions(path):
    """Every text an input(...) prompt in the script can be, in source order ("?" where it cannot be read: prompts)."""
    try:
        tree = ast.parse(path.read_text(encoding="utf8", errors="replace"))
    except (OSError, SyntaxError):
        return []
    found = []
    for node in ast.walk(tree):
        if isinstance(node, ast.Call) and isinstance(node.func, ast.Name) and node.func.id == "input":
            found.append((node.lineno, node.col_offset, prompts(node.args[0] if node.args else None)))
    return [text for _line, _col, texts in sorted(found, key=lambda f: f[:2]) for text in texts]


def fingerprint(plan):
    """A short name for exactly what a mode writes: its steps, in order, each with the library the kit pins for it (as
    the practice run's plan lists them). The same in every kit version until the author changes a step of the mode.
    None when the plan does not list its steps that way."""
    steps = PLAN.findall(plan)
    if not steps:
        return None
    return hashlib.sha256("|".join("%s:%s" % s for s in steps).encode()).hexdigest()[:16]


def practice(python, script, words):
    """Runs the mode's own --dry-run (no camera, no input). Returns (passed, output)."""
    try:
        p = subprocess.run([python, "-u", "-I", "-B", str(script)] + words + ["--dry-run"], stdin=subprocess.DEVNULL,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace", timeout=300)
        return p.returncode == 0, p.stdout
    except (OSError, subprocess.SubprocessError) as exc:
        return False, str(exc)


def kit_names(kit):
    """The kit author's own names for the kit's actions, by command and options: {("nr-off",): (name, text)}. They are
    in desktop/kit_options.json, the list the kit's own window shows. The app's copy of a kit holds the macos and
    windows folders only, so the file is read from the kit's history. Empty when the kit has none."""
    try:
        text = subprocess.run(["/usr/bin/git", "-C", str(kit), "-c", "http.lowSpeedLimit=1000", "-c", "http.lowSpeedTime=20",
                               "show", "HEAD:desktop/kit_options.json"], capture_output=True, text=True, timeout=40,
                              env=dict(os.environ, GIT_TERMINAL_PROMPT="0")).stdout
        actions = json.loads(text).get("actions", [])
    except (OSError, subprocess.SubprocessError, ValueError, AttributeError):
        return {}
    names = {}
    for action in actions if isinstance(actions, list) else []:
        if (isinstance(action, dict) and isinstance(action.get("args"), list) and all(isinstance(w, str) for w in action["args"])
                and isinstance(action.get("name"), str)):
            names[tuple(action["args"])] = (action["name"].strip(), action["text"] if isinstance(action.get("text"), str) else "")
    return names


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--kit", required=True)
    ap.add_argument("--prefix", required=True)
    ap.add_argument("--out")
    ap.add_argument("--python")
    ap.add_argument("--list", action="store_true")
    a = ap.parse_args()

    kit = Path(a.kit)
    script = kit / "windows" / "tools" / "camera_tests" / "CT6_memory_read_check" / ("%s_apply.py" % a.prefix)
    script_text = script.read_text(encoding="utf8", errors="replace") if script.is_file() else ""
    found, untested, notes = {}, {}, {}
    env_read = reads_launcher_name(kit)
    for path in sorted((kit / "macos").glob("*.command")):
        got = launcher(path, env_read)
        if got:
            found[path.stem] = got[:2]
            untested[path.stem] = got[2]
            notes[path.stem] = got[3]
    names = kit_names(kit)
    options = set(OPTION.findall(script_text))

    backs = {n: w for n, (_s, w) in found.items() if "putback" in n or "putback" in w[0]}
    applies = {n: v for n, v in found.items() if n not in backs and not n.endswith("_check") and not v[1][0].endswith("-check")}
    by_words = {tuple(w): n for n, (_s, w) in applies.items()}

    # A launcher that only adds --no-screen / --no-meta to another launcher's command is that mode with a switch
    # flipped, not a mode of its own: the app's More menu has the two switches.
    switches, variants = {}, set()
    for name, (_said, words) in applies.items():
        extra = [w for w in words[1:] if w in TOGGLES]
        base = tuple(w for w in words if w not in TOGGLES)
        if extra and base in by_words and by_words[base] != name:
            switches.setdefault(by_words[base], set()).update(extra)
            variants.add(name)

    main_name = "open_gate_apply" if "open_gate_apply" in applies else by_words.get(("apply",))
    modes = []
    for name, (said, words) in applies.items():
        if name in variants:
            continue
        title, width, height = title_of(name, said)
        is_main = name == main_name
        toggles = set(switches.get(name, ()))
        if is_main:                              # the main mode keeps both switches wherever the script has them
            toggles.update(t for t in TOGGLES if ('"%s"' % t) in script_text or ("'%s'" % t) in script_text)
        named = PUT_BACK_WITH.search(said)
        back = named.group(1) if named and named.group(1) in backs else None
        if back is None:
            same = [b for b in backs if tokens(b) == tokens(name)]
            back = same[0] if len(same) == 1 else None
        modes.append({
            "id": name, "command": words[0], "flags": words[1:], "says": said, "main": is_main,
            "title": title or ("Open gate" if name.startswith("open_gate") else name.replace("_", " ").capitalize()),
            "openGate": name.startswith("open_gate"), "width": width, "height": height,
            "notRun": bool(NOT_RUN.search(said)) or untested[name],
            # A mode for cameras set to PAL: its launcher is named so, takes --pal, or says so.
            "region": "pal" if (any(re.match(r"^pal\d*$", t) for t in name.split("_")) or "--pal" in words
                                or re.search(r"\bset to PAL\b|\bPAL only\b", said, re.I)
                                or re.search(r"^[^:]*\bPAL cameras?\b[^:]*:", said)) else None,
            "hint": "Use a V60 or V90 card" if ("300mbps" in name or "--rate300" in words) else None,
            "added": added(kit, name),
            "putback": {"id": back, "command": backs[back][0], "flags": backs[back][1:]} if back else None,
            "toggles": sorted(toggles), "closing": False, "ok": True, "why": None, "fingerprint": None, "addon": None,
        })
        # What the kit says about this mode, in all the places it says it: for telling an add-on (below).
        named = names.get(tuple(words))
        modes[-1]["_text"] = notes[name] + " " + (named[1] if named else "")
        modes[-1]["_name"] = named[0] if named and NAME.match(named[0]) else None

    # An add-on is a mode that is not an open-gate mode itself and that the kit describes as going on with one
    # ("works standalone or together with open gate", "independent of the open-gate states", "apply an open-gate state
    # first"). It takes the kit author's own name for it. Where the apply script has an option for it (the launcher
    # names one, or the option is called like the mode's command), the add-on can ride along in an open-gate mode's own
    # Apply: flags. Otherwise it is a run of its own, right after.
    def tell_addon(m, more="", same_command=False):
        if m["addon"] or m["openGate"] or not (same_command or GOES_WITH.search(m["_text"] + " " + more)):
            return
        said_option = OPTION_NAMED.search(m["_text"])
        own = "--" + m["command"]
        if said_option and said_option.group(1) in options:
            flags = [said_option.group(1)]
        elif own in options:
            flags = [own] + [f for f in m["flags"] if f != own]
        else:
            flags = []
        m["addon"] = {"flags": flags if all(f in options for f in flags) else [], "with": []}
        if m["_name"]:
            m["title"] = m["_name"]

    # The kit as a whole has not been tried on the camera: its main launcher says so.
    kit_untested = bool(untested.get(main_name))

    if a.list:
        if kit_untested:
            print("The kit's author says it is untested on this camera.")
        for m in modes:
            tell_addon(m)
            print("%-40s %-28s %s%s%s%s  %s" % (m["id"], " ".join([m["command"]] + m["flags"]), (m["added"] or "no date")[:10],
                                                "  NOT RUN" if m["notRun"] else "", "  PAL" if m["region"] else "",
                                                ("  ADD-ON" + (" (" + " ".join(m["addon"]["flags"]) + ")" if m["addon"]["flags"] else " (own run)"))
                                                if m["addon"] else "", m["title"]))
        return

    if a.python:
        session = "--no-movie-session" in script_text
        for m in modes:
            words = [m["command"]] + m["flags"]
            ok, out = practice(a.python, script, words)
            m["fingerprint"] = fingerprint(out) if ok else None
            # A kit that ends its apply with a read-only session in movie mode says so in its plan. The app then runs that
            # session itself (see runner.sh, dump), so the same practice run has to pass with --no-movie-session too.
            m["closing"] = ok and session and bool(re.search(r"then one read-only session", out, re.I))
            if ok and m["closing"]:
                ok, out = practice(a.python, script, words + ["--no-movie-session"])
            m["ok"] = ok
            m["_steps"] = len(STEP.findall(out)) if ok else 0
            if ok:
                tell_addon(m, out)
            if not ok:
                last = [ln.strip() for ln in out.splitlines() if ln.strip()]
                m["why"] = (last[-1] if last else "no output")[:200]
            if ok and m["putback"]:
                back_ok, _ = practice(a.python, script, [m["putback"]["command"]] + m["putback"]["flags"])
                if not back_ok:
                    m["putback"] = None
            print("%s %s: practice run %s" % ("ok  " if ok else "FAIL", m["id"], "passed" if ok else "did not pass (%s)" % m["why"]), flush=True)

        # Another launcher of an add-on's own command (the same thing with more options) is an add-on too.
        commands = {m["command"] for m in modes if m["addon"]}
        for m in modes:
            if m["ok"] and m["command"] in commands:
                tell_addon(m, same_command=True)

        # An add-on with options rides along with an open-gate mode only where the kit's own practice run of exactly
        # that command passes, and its plan has more steps than the mode alone. One practice run per pair.
        pairs = [(add, m) for add in modes if add["addon"] and add["addon"]["flags"] and add["ok"]
                 for m in modes if m["openGate"] and m["ok"] and not m["addon"]]

        def rides(pair):
            add, m = pair
            words = [m["command"]] + m["flags"] + [f for f in add["addon"]["flags"] if f not in m["flags"]]
            if m["closing"] or (m["main"] and session):
                words.append("--no-movie-session")
            ok, out = practice(a.python, script, words)
            return ok and len(STEP.findall(out)) > m["_steps"]

        if pairs:
            with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
                for (add, m), ok in zip(pairs, pool.map(rides, pairs)):
                    if ok:
                        add["addon"]["with"].append(m["id"])
        for add in modes:
            if add["addon"]:
                print("add-on %s: %s" % (add["id"], ("rides along with %d of the open-gate modes (%s)" % (len(add["addon"]["with"]), " ".join(add["addon"]["flags"])))
                                         if add["addon"]["with"] else "a run of its own, right after"), flush=True)

    for m in modes:
        for key in ("_text", "_name", "_steps"):
            m.pop(key, None)

    try:
        head = subprocess.run(["/usr/bin/git", "-C", str(kit), "rev-parse", "HEAD"], capture_output=True, text=True, timeout=30).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        head = ""
    result = {"scanner": SCANNER, "commit": head, "questions": questions(script), "untested": kit_untested, "modes": modes}
    out = Path(a.out)
    tmp = out.with_suffix(".tmp")
    tmp.write_text(json.dumps(result, ensure_ascii=False, indent=1), encoding="utf8")
    tmp.replace(out)
    print("%d modes listed, %d offered." % (len(modes), sum(1 for m in modes if m["ok"])))


if __name__ == "__main__":
    main()
