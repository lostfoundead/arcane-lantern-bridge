#!/bin/bash
# Arcane Lantern Bridge: runs one action of an ArcaneLantern open-gate kit and writes everything to a log file the app shows.
#   runner.sh <action> <camera_dir> <log_file> <answers_file or -> <uid:gid or -> <prefix> <repo> <commit> [options for the kit]
# Actions: install, update, modes, probe, selftest, dry, check, dump, apply, putback, reconnect.
#   update     switch to a newer version of the kit (commit = the new version; option: the firmware the app expects).
#              The new kit is downloaded beside the current one and replaces it only after kit_check.py, its own
#              no-camera dry run and its self-test all pass. Nothing is sent to a camera.
#   modes      list the kit's own modes for the app (kit_modes.py, next to this script): reads the kit's Mac launchers and
#              runs each mode's own --dry-run. Nothing is sent to a camera. Downloads the kit's history first (commits
#              only, a few KB), for the date each mode was added.
#   probe      a first look at a kit the app does not list yet (kit_probe.py, next to this script): fetches its launchers
#              and scripts as text and reads them. Nothing of the kit is run. Nothing is sent to a camera.
#   apply, putback and dry take "cmd=<the kit's command>" as their first option (cmd=apply4224, cmd=putback4224, ...):
#              the mode chosen in the app. Without it they run the kit's main apply / putback.
#   answers_file  what the kit reads its questions' answers from. The app passes a pipe and writes each answer when the
#              kit asks: the firmware version, the YES after its own confirmation, and anything else only as the user typed it.
#   dump       the kit's read-only dump; the app runs it after an apply, in movie mode, instead of the kit's own closing session
#   reconnect  the app's own test (reconnect_test.py, next to this script): two read-only Checks with a software
#              USB reconnect between them instead of a cable replug. Options: the firmware version.
#   prefix  the kit's script prefix (zv for the ZV-E1: zv_run.py, zv_apply.py)
#   repo    owner/name on GitHub;  commit  the exact commit to use (the app's built-in one, or one an update approved)
# check, dump, apply, putback and reconnect talk to the camera and must run as root (macOS keeps its own driver on the camera's USB).
ACTION="$1"; CAMDIR="$2"; LOG="$3"; ANSWERS="$4"; OWNER="$5"; PREFIX="$6"; REPO="$7"; COMMIT="$8"; shift 8
KIT="$CAMDIR/kit"
PY="$KIT/macos/.venv/bin/python"
TOOLS="$KIT/windows/tools/camera_tests/CT6_memory_read_check"
PRIVATE="$KIT/windows/camera_private"
exec >>"$LOG" 2>&1
finish() { echo; echo "### EXIT $1"; exit "$1"; }

if [ "$ACTION" = install ]; then
  if ! /usr/bin/python3 -c 'import sys; sys.exit(sys.version_info < (3, 9))' 2>/dev/null; then
    echo "Python 3.9 or later was not found. Install the Xcode Command Line Tools (xcode-select --install) and try again."
    finish 1
  fi
  mkdir -p "$KIT" && cd "$KIT" || finish 1
  echo "Downloading $REPO at ${COMMIT:0:10} ..."
  if [ ! -d .git ]; then
    git init -q . || finish 1
    git remote add origin "https://github.com/$REPO.git" || finish 1
  fi
  git sparse-checkout set macos windows || finish 1
  git fetch -q --depth 1 --filter=blob:none origin "$COMMIT" || { echo "The download failed."; finish 1; }
  git checkout -q --detach FETCH_HEAD || finish 1
  if [ "$(git rev-parse HEAD)" != "$COMMIT" ]; then
    echo "The downloaded kit is not the version that was asked for. Stopped."
    finish 1
  fi
  if [ ! -f "$TOOLS/${PREFIX}_run.py" ] || [ ! -f "$TOOLS/${PREFIX}_apply.py" ]; then
    echo "This kit does not have the scripts the app expects (${PREFIX}_run.py, ${PREFIX}_apply.py). Stopped."
    finish 1
  fi
  echo "Creating the Python environment ..."
  /usr/bin/python3 -m venv "$KIT/macos/.venv" || finish 1
  "$PY" -m pip install --quiet --upgrade pip || finish 1
  echo "Installing the kit's packages ..."
  "$PY" -m pip install --quiet -r "$KIT/macos/requirements.txt" || finish 1
  echo "The kit is ready."
  finish 0
fi

if [ "$ACTION" = update ]; then
  EXPECT_FW="$1"
  HERE="$(cd "$(dirname "$0")" && pwd)"
  STAGE="$CAMDIR/kit-new"; OLD="$CAMDIR/kit-old"
  fail() { echo "@@ FAILED $1"; rm -rf "${STAGE:?}"; finish 1; }
  [ -x "$PY" ] || fail "no kit is downloaded for this camera yet."
  rm -rf "${STAGE:?}"
  mkdir -p "$STAGE" && cd "$STAGE" || fail "the app could not make a folder for the new kit."
  echo "Downloading $REPO at ${COMMIT:0:10} ..."
  git init -q . && git remote add origin "https://github.com/$REPO.git" || fail "git could not start the download."
  git sparse-checkout set macos windows || fail "git could not start the download."
  git fetch -q --depth 1 --filter=blob:none origin "$COMMIT" || fail "the download failed. Check the internet connection."
  git checkout -q --detach FETCH_HEAD || fail "the download could not be unpacked."
  [ "$(git rev-parse HEAD)" = "$COMMIT" ] || fail "the download is not the version that was asked for."
  echo "@@ step 1"
  # Steps 2 and 3: the firmware it is for, and the questions and commands the app relies on. Reads the scripts only.
  if ! /usr/bin/python3 -I -B "$HERE/kit_check.py" --kit "$STAGE" --prefix "$PREFIX" --firmware "$EXPECT_FW"; then
    rm -rf "${STAGE:?}"; finish 1
  fi
  echo "Creating the Python environment ..."
  NPY="$STAGE/macos/.venv/bin/python"
  NTOOLS="$STAGE/windows/tools/camera_tests/CT6_memory_read_check"
  /usr/bin/python3 -m venv "$STAGE/macos/.venv" || fail "the new kit's Python environment could not be made."
  "$NPY" -m pip install --quiet --upgrade pip || fail "the new kit's packages could not be installed."
  "$NPY" -m pip install --quiet -r "$STAGE/macos/requirements.txt" || fail "the new kit's packages could not be installed."
  echo "Practice run, no camera ..."
  "$NPY" -u -I -B "$NTOOLS/${PREFIX}_apply.py" apply --dry-run </dev/null || fail "the new kit's own practice run did not pass."
  echo "Self-test, no camera ..."
  "$NPY" -u -I -B "$NTOOLS/${PREFIX}_run.py" check --selftest </dev/null || fail "the new kit's own self-test did not pass."
  echo "@@ step 4"
  # Switch: the current kit becomes kit-old (one previous version is kept), the new one takes its place.
  rm -rf "${OLD:?}"
  mv "$KIT" "$OLD" || fail "the current kit could not be moved aside."
  if ! mv "$STAGE" "$KIT"; then mv "$OLD" "$KIT"; fail "the new kit could not be moved into place."; fi
  # The Python environment moved with the folder. If it does not survive the move, build it again in place.
  if ! "$PY" -I -c 'import usb, libusb_package' 2>/dev/null; then
    /usr/bin/python3 -m venv --clear "$KIT/macos/.venv" && "$PY" -m pip install --quiet --upgrade pip \
      && "$PY" -m pip install --quiet -r "$KIT/macos/requirements.txt" && "$PY" -I -c 'import usb, libusb_package' \
      || { mv "$KIT" "$STAGE"; mv "$OLD" "$KIT"; fail "the new kit did not work after the switch. The previous kit is back."; }
  fi
  # Saved sessions (the kit's camera_private folder) go with the kit in use.
  if [ -d "$OLD/windows/camera_private" ]; then
    mkdir -p "$PRIVATE"
    for d in "$OLD/windows/camera_private"/*; do
      [ -e "$d" ] && [ ! -e "$PRIVATE/$(basename "$d")" ] && mv "$d" "$PRIVATE/"
    done
  fi
  echo "$COMMIT" > "$CAMDIR/approved-commit"
  echo "@@ step 5"
  echo "The kit is updated. Run Check before the next Apply."
  finish 0
fi

if [ "$ACTION" = probe ]; then
  # A first look at a kit the app does not list yet (camera_dir = a folder of the probe's own, prefix = the kit's id,
  # repo = its repository). Fetches the launchers and scripts only, as text, and reads them (kit_probe.py). Nothing
  # of the kit is run and nothing is sent to a camera.
  HERE="$(cd "$(dirname "$0")" && pwd)"
  case "$PREFIX" in ""|*[!a-z0-9]*) echo "runner.sh: \"$PREFIX\" is not a kit's name."; finish 2 ;; esac
  rm -rf "${CAMDIR:?}"
  mkdir -p "$CAMDIR/kit" && cd "$CAMDIR/kit" || finish 1
  echo "Looking at $REPO (launchers and scripts only) ..."
  GIT_TERMINAL_PROMPT=0 git -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=20 clone -q --depth 1 --filter=blob:none \
    --no-checkout "https://github.com/$REPO.git" . || { echo "The download failed."; finish 1; }
  git sparse-checkout set --no-cone '/macos/*.command' '/macos/requirements.txt' '/macos/run.sh' \
    '/windows/tools/camera_tests/CT6_memory_read_check/*_run.py' \
    '/windows/tools/camera_tests/CT6_memory_read_check/*_apply.py' || finish 1
  GIT_TERMINAL_PROMPT=0 git -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=20 checkout -q || { echo "The download failed."; finish 1; }
  /usr/bin/python3 -I -B "$HERE/kit_probe.py" --kit "$CAMDIR/kit" --id "$PREFIX" --out "$CAMDIR/probe.json"
  finish $?
fi

if [ ! -x "$PY" ]; then
  echo "This camera's kit is not downloaded yet."
  finish 1
fi
if [ "$ACTION" = modes ]; then
  HERE="$(cd "$(dirname "$0")" && pwd)"
  if [ "$(git -C "$KIT" rev-parse --is-shallow-repository 2>/dev/null)" = true ]; then
    echo "Downloading the kit's history (dates only) ..."
    GIT_TERMINAL_PROMPT=0 git -C "$KIT" -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=20 fetch -q --filter=blob:none \
      --unshallow origin "$(git -C "$KIT" rev-parse HEAD)" || echo "The history could not be downloaded. The modes are listed without dates."
  fi
  echo "Reading the kit's modes and running each one's practice run (no camera) ..."
  /usr/bin/python3 -I -B "$HERE/kit_modes.py" --kit "$KIT" --prefix "$PREFIX" --python "$PY" --out "$CAMDIR/modes.json"
  finish $?
fi

IN=/dev/null
[ "$ANSWERS" != "-" ] && IN="$ANSWERS"
# The mode chosen in the app: the kit's own command for it. Letters, digits and dashes only, as the kits name them.
CMD=""
case "${1:-}" in cmd=*) CMD="${1#cmd=}"; shift ;; esac
case "$CMD" in
  *[!a-z0-9-]*|-*) echo "runner.sh: \"$CMD\" is not a kit command. Nothing was sent."; finish 2 ;;
esac
case "$ACTION" in
  selftest) "$PY" -u -I -B "$TOOLS/${PREFIX}_run.py" check --selftest "$@" <"$IN" ;;
  dry)      "$PY" -u -I -B "$TOOLS/${PREFIX}_apply.py" "${CMD:-apply}" --dry-run "$@" <"$IN" ;;
  check)    "$PY" -u -I -B "$TOOLS/${PREFIX}_run.py" check --go "$@" <"$IN" ;;
  dump)     "$PY" -u -I -B "$TOOLS/${PREFIX}_run.py" dump --go "$@" <"$IN" ;;
  apply)    "$PY" -u -I -B "$TOOLS/${PREFIX}_apply.py" "${CMD:-apply}" "$@" <"$IN" ;;
  putback)  "$PY" -u -I -B "$TOOLS/${PREFIX}_apply.py" "${CMD:-putback}" "$@" <"$IN" ;;
  reconnect) "$PY" -u -I -B "$(dirname "$0")/reconnect_test.py" --kit "$KIT" --prefix "$PREFIX" --firmware-shown "$1" </dev/null ;;
  *) echo "runner.sh: unknown action $ACTION"; finish 2 ;;
esac
STATUS=$?
# A live run saves its sessions as root: give them back to the user.
if [ "$OWNER" != "-" ] && [ -d "$PRIVATE" ]; then chown -R "$OWNER" "$PRIVATE"; fi
finish $STATUS
