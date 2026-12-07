# Arcane Lantern Bridge

A Mac app that puts a simple window in front of the [ArcaneLantern](https://github.com/ArcaneLantern) open-gate kits for Sony cameras.

### [⬇ Download for Mac](https://github.com/lostfoundead/arcane-lantern-bridge/releases/latest/download/Arcane-Lantern-Bridge-macOS.zip)

Unzip it and drag the app into Applications. Apple silicon, macOS 13 or later. The first time you open it, macOS needs [one extra step](#get-it).

The same app is also in the file list above, as `Arcane Lantern Bridge.app`. So the green **Code → Download ZIP** button works too: it gives you the app and the source code together.

You pick your camera, follow four steps, and the app runs the kit for you: it checks the camera, applies open gate, and tells you when it is safe to unplug. The kits do the real work. This app only downloads them, runs their own scripts unchanged, and explains what is happening in plain words.

![The main window](docs/main.png)

> [!WARNING]
> **These are experimental features, still being tested.** The kits write to the running camera's memory (never its firmware or settings), and a battery pull undoes everything. Even so: use them with care, not on a shoot you can't repeat, and read your camera's kit page first for what works and what to avoid. You use this at your own risk.

## What it does

- **Four steps, top to bottom.** Confirm the firmware version, get the camera ready, choose a mode, run.
- **The kit's own modes.** Step 3 lists the modes the kit offers, read from the kit itself, under the day each was added. New modes show up after a kit update, with no new version of the app. A mode the kit's author has not run on a camera says so, and a mode for cameras set to PAL is labelled. A kit its author has not tried on the camera at all says so at the top of that camera's page.
- **Add-ons (new in 0.5.0).** Where a kit has extras that go on together with an open-gate mode (noise reduction off, a De-Squeeze Display menu, a faster RAW burst on the ZV-E1), step 3 has an **Add-ons** list with a tick box for each. The list is read from the kit, so new add-ons arrive with a kit update. **Not yet run on a camera through this app** (see [Add-ons](#add-ons)).
- **Check before Apply.** Apply stays locked until the kit's read-only Check says the camera is READY.
- **Sees the cable.** The app shows whether the camera is connected as a USB drive, and prompts you whenever the cable has to come out and go back in. A step is only ticked when the Mac has seen it happen.
- **Reports for the kit's author.** **Send a report** saves one file (the app's log and the kit's own records) and opens the kit's issues page with a summary ready to paste. The app sends nothing itself.
- **Ejects the camera for you.** The last card has an **Eject camera** button, so unplugging doesn't bring up macOS's "not ejected properly" warning.
- **Plain-words results.** A done card says when you can unplug. A NOT READY result says why (for example "half-applied from an earlier Apply") and what to do.
- **Says why a run stopped.** If the kit stops partway, a card gives the reason in plain words (a PAL mode on an NTSC camera, a camera that would not switch to service mode, a Mac still using the memory card), what is left in the camera, and the way back.
- **Kit updates, tested first.** The app checks GitHub for a newer kit and only switches to it if it passes a set of no-camera tests (see [Kit updates](#kit-updates)).
- **Check for updates.** One line at the foot of the camera list. The app looks on GitHub each time it opens, and again when you click the line: a newer kit for each camera on your Mac, a newer version of the app itself, and new camera kits from the kits' author. Each has its own button on the card, and nothing changes until you click one (see [Updates](#updates)).

| Confirm and apply | Done | Kit update available |
| --- | --- | --- |
| ![The Apply card](docs/apply.png) | ![The done card](docs/done.png) | ![The update line](docs/update.png) |

| The kit's modes | A run that stopped | A report for the kit's author |
| --- | --- | --- |
| ![The mode list](docs/modes.png) | ![The stopped card](docs/stopped.png) | ![The report card](docs/report.png) |

| Check for updates | Add-ons |
| --- | --- |
| ![The updates card](docs/updates.png) | ![The add-ons list](docs/addons.png) |

## Cameras

| Camera | Kit | Status with this app |
| --- | --- | --- |
| ZV-E1 (firmware 2.02) | [zve1-open-gate-test](https://github.com/ArcaneLantern/zve1-open-gate-test) | Tested on an NTSC camera: Check, Apply, the camera's own check, and recorded clips in two modes: 3840 × 2560, and 4224 × 2816 at 300 Mbps |
| A7S III, FX3, FX30, FX6, A6700, FX2 | [ArcaneLantern's repositories](https://github.com/orgs/ArcaneLantern/repositories) | Not run on a camera with this app. Their kits have the layout the app expects and pass its no-camera checks |
| A7R V (firmware 4.00), A9 III (firmware 4.00), ZV-E10 II (firmware 1.02) | [ArcaneLantern's repositories](https://github.com/orgs/ArcaneLantern/repositories) | Added 30 November 2026. **The kits' author marks each of these kits as untested on its camera**, and the app says so at the top of that camera's page. Not run on a camera with this app either. The kits download, and their open-gate modes pass the app's no-camera checks |

The A7R V and A9 III kits ask their owners to run a first test (`test0`) before the open gate. The app does not offer those test launchers yet (see Modes below), so run them from the kit itself, in Terminal, as the kit's own page describes.

The FX2 starts on an older kit. Its newer kits ask an extra question (NTSC or PAL); the app shows a question like that to you and passes on what you type, so they arrive as an ordinary kit update.

Two ZV-E1 modes have been run on a camera with this app, both on an NTSC camera: the main mode (3840 × 2560), and 4224 × 2816 at 300 Mbps with the kit of 29 November 2026 (SteadyShot off, a short clip). Every other mode in the list is offered because its own no-camera practice run passes, not because anyone has tried it here.

## Get it

**Download:** get [Arcane-Lantern-Bridge-macOS.zip](https://github.com/lostfoundead/arcane-lantern-bridge/releases/latest/download/Arcane-Lantern-Bridge-macOS.zip), unzip it, and drag `Arcane Lantern Bridge.app` into Applications. That zip holds only the app. The green **Code → Download ZIP** button gives you the same app plus the source code; the app is the one with the icon, in the folder you unzip.

**The first time you open it:** the app is not signed with a paid Apple developer certificate, so macOS blocks it once.

1. Open the app. macOS says it can't be opened. Click **Done**.
2. Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.
3. Confirm with your password or Touch ID. From then on it opens normally.

On macOS 14 or earlier, right-click the app and choose **Open** instead.

**Or build it yourself** (Apple silicon Mac, macOS 13 or later; needs only the Xcode Command Line Tools, `xcode-select --install`):

```bash
./build.sh
```

The app lands in `build/Arcane Lantern Bridge.app`. The ready-made copy at the top of the project is left alone.

## Use it

1. **Confirm the firmware version.** Look it up on the camera before you connect it (Menu → Setup → Version). The camera's screen is off while it is plugged in.
2. **Get the camera ready.** Battery out for 10 seconds, back in, on in Stills mode, USB mode set to Mass Storage, then connect it.
3. **Choose a mode.** The list has the kit's modes, newest first, and the newest is selected when the list arrives, so check which one is shown. The kit's main mode is always in it. A mode marked "Not run yet" is one its author has not tried on a camera. A mode marked "PAL cameras" is for a camera set to PAL: on an NTSC camera, pick one without PAL in its name.
4. **Run.** Click **Check camera**. When it says READY, click **Apply** and follow the prompts. When the last step passes, the app shows a done card: eject, unplug, switch to movie mode and record. The camera's own check in movie mode is an optional extra on that card.

While open gate is on, keep the camera switched on, record at 24p only, and don't play open-gate clips back on the camera: playback may crash or freeze it.

To go back to stock, pull the battery for 10 seconds. The power switch alone is not enough: on the ZV-E1 it leaves the camera half-applied, and the app will tell you so at the next Check.

Anything that talks to the camera asks for your Mac password, because macOS only hands a camera's USB connection to an administrator. The password goes once to macOS's own `sudo` and is not stored.

## How it works

- `Arcane Lantern Bridge.app` is the ready-made app, built from the source here.
- `Sources/main.swift` is the whole app (SwiftUI, one file).
- `runner.sh` runs one action of a kit (download, check, apply, put back, update) and writes everything to a log the app shows under **Show log**.
- `kit_check.py` decides whether a newer kit is one the app can drive.
- `kit_probe.py` takes a first, read-only look at a camera kit the app does not list yet (see [Updates](#updates)).
- `kit_modes.py` reads the kit's modes for step 3 (see [Modes](#modes)).
- `reconnect_test.py` is a read-only test of whether the camera reconnects by itself between sessions.
- Kits and results live in `~/Library/Application Support/ArcaneLanternBridge/cameras/<camera>/kit`.

### Kit updates

The app answers two of the kit's questions for you: the firmware version you typed, then the typed YES after you confirm. Any other question a kit asks is shown to you as the kit wrote it, and what you type is passed on unchanged. A newer kit that dropped one of the two, or asked something the app could not show, would go wrong, so the app never just takes the newest one. **Update kit** downloads it beside the current kit and switches only if all of this passes, with no camera involved:

1. it is still for the firmware the app expects;
2. it still asks for the firmware version and for one YES before a write, asks nothing the app could not show you, and still has the commands the app uses;
3. the kit's own practice run and self-test pass.

If anything fails, the current kit stays and the app says why. After an update, Apply locks again until a fresh Check says READY.

### Add-ons

*New in version 0.5.0. Nobody has run an add-on on a camera through this app yet: try one on a day when a battery pull costs you nothing, and send a report either way.*

A camera holds one open-gate mode at a time. Some kits also ship extras that go on together with it. The app reads them from the kit:

- **What counts as an add-on.** A mode that is not an open-gate mode itself and that the kit's author describes as going with one: "works standalone or together with open gate", "independent of the open-gate states", "apply an open-gate state first". It is listed under the author's own name for it (from the kit's `desktop/kit_options.json`). Any other new mode simply shows up in the mode list as before.
- **With the Apply.** Where the kit's apply script has options for an add-on (noise reduction off: `--nr-off`), the add-on rides along in the open-gate mode's own Apply, in the same USB session. An add-on is only offered this way for a mode whose practice run passed with those options, and before the Apply the app runs the kit's practice run of exactly what it is about to send. If the kit refuses the combination, nothing is sent.
- **Right after the Apply.** An add-on without such options (the De-Squeeze Display menu, the RAW burst) is a run of its own: the kit's own command for it, started once the camera has come back on USB. If the kit stops it, the open-gate mode stays applied and the done card says what was not added.
- **Going back.** Put back undoes the open-gate mode only. A 10-second battery pull clears everything, add-ons included.
- An add-on can still be picked as a mode by itself in the list. It is never the mode selected by default.

What the kits' authors report for the ZV-E1 add-ons: the De-Squeeze Display menu and the RAW burst have each been run on an NTSC ZV-E1 on top of open gate; noise reduction off was added on 2 December 2026 with no such report yet.

### Updates

**Check for updates** looks at three things on GitHub. It sends nothing but the names of the repositories it asks about.

- **Kits for the cameras on your Mac.** The same check as the line under each camera's name. The card says what a newer kit adds (its new launchers), and its button runs the tested kit update described above.
- **The app itself.** From version 0.4.0 on, the app can replace itself with a newer release of this project: it downloads the release's zip, checks that it is this app, the version the release named, and that its signature seals every file in it, then quits, puts the new version where the old one was and opens it. The previous version is kept in the app's own folder until the next update. The app is not signed with an Apple developer certificate, so this check cannot prove who built the download: the update is as trustworthy as this project's GitHub releases. If you would rather update by hand, the download link at the top always has the newest version.
- **New camera kits.** The app reads the kit author's list of repositories. For a kit it does not list, it fetches the launchers and scripts as text into a folder of its own and reads them (`kit_probe.py`): which scripts the kit has, which firmware it is for, and whether it passes the checks a kit update has to pass. Nothing of the kit is run. A kit that passes gets an **Add** button; one that does not is listed with the reason. A camera added this way says so at the top of its page, because nobody but the app's no-camera checks has looked at its kit.

What this cannot do: when the kits' author changes how kits are built in a way the app cannot read, someone has to write a new version of the app. The button then brings that version to everyone.

### Modes

Every kit ships one Mac launcher per mode in its `macos` folder. After a download or an update the app reads them (`kit_modes.py`, up to a minute, no camera):

- Only launchers of the plain kind are offered: one line that hands a command to the kit's own apply script. Kits may put a few lines around it that set the kit's version, name the Terminal window, print plain text or pass the exit status on; those are read too, in whatever order (the A7R V, A9 III, ZV-E10 II and newer FX2 kits each do it a little differently). So is the line the A7S III kit of 6 December 2026 added, which names the launcher for the kit's own closing message (read from version 0.5.1 on, and only while no script of the kit reads that name). A launcher with its own logic is left out.
- A launcher that hands the apply script an option and no command (the Big 6 Home Screen launchers of the A7S III and A7R V kits, `--big6-only`) is not offered yet.
- Each mode's own practice run (`--dry-run`) has to pass before the mode is listed.
- A kit's test launchers that pass `--movie-check` (the A6700, A7R V, A9 III and ZV-E10 II kits have them) are not offered yet: the app runs the closing movie-mode check itself, and those launchers refuse the option the app uses for that. The app says how many modes it holds back.
- A launcher whose comments say "UNTESTED ON" its camera is listed as not run yet. When the kit's main launcher says so, the camera's page says the kit is not tested on that camera.
- The date beside a mode is the day its launcher was added to the kit, from the kit's history.
- **Put back** runs the put back the kit names for the picked mode. Where the kit names none, the button is off and a 10-second battery pull is the way back.
- The kit's read-only check knows the main mode only. After any other mode the done card says the steps passed and that the closing check can't confirm it.
- The app carries a short list of what owners have found with one exact version of a mode: known to freeze, or run on a camera. Each entry is tied to the mode's steps, so it stops applying by itself when the kit's author changes the mode.

### A note on macOS 27

On macOS 27, a command started through the system's own password dialog (`osascript … with administrator privileges`) is refused the camera's USB interface: libusb reports `IOCreatePlugInInterfaceForService: out of resources` and nothing is sent. The same command through `sudo` works, from Terminal and from an app. That is why this app asks for the password itself and pipes it to `sudo`.

## Contributing

Ideas, bug reports and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

Questions about what open gate does on your camera, and reports about the kits themselves, belong in that camera's kit repository.

## Credits

- The open-gate kits, and everything they found inside these cameras, are by [ArcaneLantern](https://github.com/ArcaneLantern). This app is a front end for them and is not an official ArcaneLantern project.
- The kits connect to the camera with [Sony-PMCA-RE](https://github.com/ma1co/Sony-PMCA-RE) by ma1co.

## Licence

GPL-3.0, the same licence as the kits. See [LICENSE](LICENSE).
