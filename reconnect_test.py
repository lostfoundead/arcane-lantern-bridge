"""Arcane Lantern Bridge: can the Mac reconnect the camera itself, so no one has to unplug and replug the USB cable?

  reconnect_test.py --kit <kit folder> --prefix zv --firmware-shown 2.02

Reads only. It never writes to the camera's memory:
  1. Runs the kit's own read-only Check (one service session, exactly as the kit does it).
  2. Watches what the camera shows up as for 30 seconds after the session ends.
  3. If it is not back as a USB drive by itself, asks macOS to reconnect it (a USB port reset: the camera sees the
     connection drop and come back, as with a replug; its power and memory are not touched).
  4. If it comes back as a USB drive, runs the same read-only Check again. Only that second Check finishing proves
     the camera takes a new session after a software reconnect.

Exit 0: works. Exit 3: the cable is still needed. Exit 1: the test could not be run.
Needs root for the Check sessions and the port reset (macOS holds the camera with its own driver).
"""
import argparse
import os
import re
import subprocess
import sys
import time
from pathlib import Path

SONY = 0x054C


def say(*a):
    print(*a, flush=True)


def stop(code, *lines):
    for line in lines:
        say(line)
    sys.exit(code)


def parse():
    ap = argparse.ArgumentParser()
    ap.add_argument("--kit", required=True)
    ap.add_argument("--prefix", required=True)
    ap.add_argument("--firmware-shown", required=True)
    return ap.parse_args()


A = parse()
TOOLS = Path(A.kit) / "windows" / "tools" / "camera_tests"
RUN = TOOLS / "CT6_memory_read_check" / ("%s_run.py" % A.prefix)
LISTER = TOOLS / "CT1_usb_first_contact" / "ct1_stage2_service.py"


def state():
    """drive, service or other: the same test the kit itself uses while it waits for a replug."""
    r = subprocess.run([sys.executable, "-I", "-B", str(LISTER), "--list"], capture_output=True, text=True,
                       encoding="utf8", errors="replace", cwd=str(LISTER.parent))
    m = re.search(r"libusb sees: (\d+) Sony mass-storage device\(s\).*?, (\d+) Sony service device\(s\)", r.stdout)
    if not m:
        return "other"
    msc, service = int(m.group(1)), int(m.group(2))
    return "drive" if msc == 1 and service == 0 else "service" if service else "other"


NAMES = {"drive": "a USB drive", "service": "the service device", "other": "nothing (not connected)"}


def watch(seconds, label):
    """Log every change of what the camera shows up as. Returns the last state; stops early once it is a drive."""
    end, last = time.time() + seconds, None
    while True:
        s = state()
        if s != last:
            say("  %5.1f s  %s: %s" % (seconds - max(0, end - time.time()), label, NAMES[s]))
            last = s
        if s == "drive" or time.time() > end:
            return s
        time.sleep(1)


def check(n):
    say()
    say("=" * 78)
    say("Session %d: the kit's read-only Check" % n)
    rc = subprocess.run([sys.executable, "-u", "-I", "-B", str(RUN), "check", "--go", "--firmware-shown", A.firmware_shown],
                        stdin=subprocess.DEVNULL).returncode
    say("Session %d ended with code %d." % (n, rc))
    return rc


def reset_port():
    """A USB port reset through libusb. On macOS libusb does it by asking IOKit to re-enumerate the device."""
    import usb.core
    import usb.util
    import libusb_package
    devs = [d for d in libusb_package.find(find_all=True) if d.idVendor == SONY]
    if len(devs) != 1:
        say("  Found %d Sony USB devices, not one: no reset sent." % len(devs))
        return False
    d = devs[0]
    say("  Resetting the USB connection of %04x:%04x ..." % (d.idVendor, d.idProduct))
    try:
        d.reset()
        say("  The reset was accepted.")
    except usb.core.USBError as exc:
        # After a re-enumeration libusb reports the old device as gone when its descriptors changed: that is expected
        # here, since the camera should come back as a different device (a drive, not the service device).
        say("  libusb answered: %s (expected if the camera came back as a different device)." % exc)
    finally:
        try:
            usb.util.dispose_resources(d)
        except Exception:
            pass
    return True


def main():
    for f in (RUN, LISTER):
        if not f.is_file():
            stop(1, "This kit does not have %s: the test needs it." % f.name)
    say("Reconnect test: reads only, nothing is written to the camera.")
    s = state()
    say("Before: the camera shows as %s." % NAMES[s])
    if s != "drive":
        stop(1, "The camera must be connected as a USB drive first: battery out 10 seconds, back in, on in stills mode,",
             "USB Connection Mode: Mass Storage, then connect it.")
    if os.geteuid() != 0:
        stop(1, "The test needs admin rights (macOS holds the camera with its own driver).")

    if check(1) != 0:
        stop(1, "The first read-only Check did not finish, so the reconnect could not be tested. See its output above.")

    say()
    say("=" * 78)
    say("After the session: watching for 30 seconds without touching anything.")
    s = watch(30, "camera shows as")
    how = "by itself"
    if s != "drive":
        say("Not back as a USB drive by itself. Asking macOS to reconnect it (no cable needed) ...")
        if not reset_port():
            stop(3, "RECONNECT VERDICT: NEEDS THE CABLE (the camera could not be found to reconnect it)",
                 ">>> Unplug the USB cable and plug it in again. Nothing was written to the camera.")
        s = watch(30, "after the reset, camera shows as")
        how = "after a software reconnect"
    if s != "drive":
        stop(3, "RECONNECT VERDICT: NEEDS THE CABLE (the camera did not come back as a USB drive)",
             ">>> Unplug the USB cable and plug it in again. Nothing was written to the camera.")

    say("The camera is back as a USB drive %s." % how)
    time.sleep(3)  # let macOS mount the card again before the next session takes it over
    if check(2) != 0:
        stop(3, "RECONNECT VERDICT: NEEDS THE CABLE (back as a drive %s, but the second session did not finish)" % how,
             ">>> Unplug the USB cable and plug it in again. Nothing was written to the camera.")
    say()
    say("RECONNECT VERDICT: WORKS (%s, and a new session ran)" % how)
    say("The app could do the unplug and replug between apply steps itself. Nothing was written to the camera.")


if __name__ == "__main__":
    main()
