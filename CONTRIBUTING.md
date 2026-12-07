# Contributing

Thanks for wanting to make this better. This app runs code that writes to a camera's memory, so a few rules keep it safe.

## Ground rules

1. **The kits run unchanged.** The app downloads a kit and runs its own scripts. Don't patch a kit, skip its checks, or answer a question it asks in a way the user did not confirm.
2. **Test without a camera first.** The app has demo modes that show every screen with sample data and run nothing:

   ```bash
   ZVE1_DEMO=idle "build/Arcane Lantern Bridge.app/Contents/MacOS/ArcaneLanternBridge"
   ```

   Modes: `idle`, `menu`, `mainmode`, `pal`, `palmenu`, `palconfirm`, `ran`, `ranmenu`, `ranconfirm`, `randone`, `stopped`, `stoppedearly`, `scanning`, `ready`, `confirm`, `question`, `run`, `replug`, `movieopen`, `movie`, `movieback`, `checking`, `done`, `doneeject`, `doneejected`, `donechecked`, `report`, `reportsaved`, `modedone`, `notready`, `update`, `updating`, `updatefail`, `updated`, `new`, `newcam`, `newcamkit`, `updates`, `updatesadd`, `updatesmany`, `updatesnone`, `autocam`, `addons`, `addonsmenu`, `addonsconfirm`, `addonswait`, `addonsdone`. Add `ZVE1_SNAPSHOT=/path/file.png` to save a picture of the window and quit.

   There is also a self-test of the part that passes a mode and its answers to a kit. It runs the real code against a stand-in kit in a folder of its own, with no camera and no password, and writes one PASS or FAIL line per check:

   ```bash
   ALB_SELFTEST=/tmp/selftest.txt "build/Arcane Lantern Bridge.app/Contents/MacOS/ArcaneLanternBridge"
   ```

   Two more test runs use the network and still change nothing of yours. `ALB_LOOK_TEST=/tmp/look.txt` takes one real look on GitHub (newer app, new camera kits) in a folder of its own and writes down what it found. `ALB_UPDATE_TEST=/tmp/update.txt` runs the app's own update for real, without opening the new version afterwards: use it on a copy of the app whose version you have set lower (`PlistBuddy -c 'Set :CFBundleShortVersionString 0.0.1'`, then `codesign --force --deep -s -`), never on the app you use.

   To see which modes the app would list for a kit you have cloned: `python3 kit_modes.py --kit <kit folder> --prefix zv --list`.
3. **Say what changes on the camera.** If a change affects what is sent to a camera, or when, say so plainly in the pull request, and say which camera and firmware you tested it on. Changes to the Apply path need a test on a real camera before they are merged.
4. **Show visual changes.** Add a before and after screenshot for anything that changes how the window looks.
5. **Plain words.** Text in the app is written as short instructions a non-technical person can follow.
6. **Leave the ready-made app alone.** `Arcane Lantern Bridge.app` at the top of the project is the built app people download. Don't change it in a pull request: nobody can review a built app, and this one asks for a Mac password. Pull requests that touch it are not merged. The maintainer rebuilds it from the merged source with `./build.sh --ready`.

## Building

Apple silicon Mac, macOS 13 or later, Xcode Command Line Tools only:

```bash
./build.sh
```

The code avoids `@State` on purpose: its macro needs full Xcode, and the build must work with the Command Line Tools alone. State lives in the `Model` class.

## Good first things to work on

- **Modes nobody has run:** on the ZV-E1 only the main mode and 4224 × 2816 at 300 Mbps have been run on a camera through this app, both on an NTSC camera. Reports on any other mode or camera are welcome: **Send a report** in the app packs what is needed.
- **FX2:** its newer kits ask "NTSC or PAL", which the app now shows to the user. Nobody has run that on a camera.
- **Launchers the app leaves out:** the FX2's `arm_open_gate` and `open_gate_fast` have their own logic, so they are not in the list. The Big 6 Home Screen launchers (A7S III and A7R V kits of 6 December 2026) hand the apply script an option and no command (`apply --big6-only`), which the app's runner cannot pass on yet.
- **A kit's YES question:** the app types YES itself only to a prompt that says it is the write. Since 0.5.1 the check also reads a prompt worded two ways (`"Type YES to %s: " % ("run the read-only check" if ... else "write to the camera's memory")`, A7R V kit of 6 December 2026): each wording counts as its own question, and the read-only one would be shown to the user.
- **A7 IV and A7C II:** their kits use different launchers (4K and 5.7K variants) and are not in the app yet.
- **Add-ons on a camera:** version 0.5.0 can send a kit's add-ons with an open-gate mode (in the same Apply, or as a run right after it). That has only been tried against a stand-in kit and the kits' own practice runs. A report from a real camera, working or not, is the most useful thing right now. The wait before a run right after an Apply (`followUpTick`: 8 seconds, with the camera back as a USB drive for 3) is a guess.
- **New kits arrive by themselves now:** a kit that passes `kit_probe.py` can be added from the updates card with no change to the app. The kits below do not pass yet.
- **A1, A1 II, A7 III, A7C and A7S:** not in the app yet. The A7S kit (30 November 2026) has no Mac launchers. The A1 kit asks its two questions in two places, which the app's check refuses as written; the A1 II and A7 III kits have test launchers only; the A7C kit has no Mac launchers.
- **Test launchers with `--movie-check`** (A6700, A7R V, A9 III, ZV-E10 II): held back, because the app adds `--no-movie-session` to run the closing check itself and the kits refuse the two together. The A7R V and A9 III kits ask for `test0` first, so offering these tests matters there.
- **A7R V, A9 III and ZV-E10 II:** added on 30 November 2026 and marked untested on the camera by the kits' author. Nobody has run them on a camera through this app.
- **Clip checker:** read the newest clips off the card and flag any that came out letterboxed.

## Reporting a problem

Open an issue with your camera, firmware, macOS version, and the text from **Show log**. The log does not contain your password. If the problem is with what a kit does on the camera, report it in that kit's repository instead.
