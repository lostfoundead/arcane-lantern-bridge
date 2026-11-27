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

- **Four steps, top to bottom.** Confirm the firmware version, get the camera ready, choose features, run.
- **Check before Apply.** Apply stays locked until the kit's read-only Check says the camera is READY.
- **Sees the cable.** The app shows whether the camera is connected as a USB drive, and prompts you whenever the cable has to come out and go back in.
- **Plain-words results.** A done card says when you can unplug. A NOT READY result says why (for example "half-applied from an earlier Apply") and what to do.
- **Kit updates, tested first.** The app checks GitHub for a newer kit and only switches to it if it passes a set of no-camera tests (see [Kit updates](#kit-updates)).

| Confirm and apply | Done | Kit update available |
| --- | --- | --- |
| ![The Apply card](docs/apply.png) | ![The done card](docs/done.png) | ![The update line](docs/update.png) |

## Cameras

| Camera | Kit | Status with this app |
| --- | --- | --- |
| ZV-E1 (firmware 2.02) | [zve1-open-gate-test](https://github.com/ArcaneLantern/zve1-open-gate-test) | Tested on a camera: Check, Apply, the closing movie-mode check, and a recorded 3840 × 2560 clip |
| A7S III, FX3, FX30, FX6, A6700, FX2 | [ArcaneLantern's repositories](https://github.com/orgs/ArcaneLantern/repositories) | Not run on a camera with this app. Their kits have the layout the app expects and pass its no-camera checks |

The FX2 stays on an older kit for now: its newer kits ask an NTSC or PAL question the app does not answer yet.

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
3. **Choose features.** Open gate.
4. **Run.** Click **Check camera**. When it says READY, click **Apply** and follow the prompts. At the end the app asks you to switch to movie mode for one last read-only check, then shows a done card.

While open gate is on, keep the camera switched on, record at 24p only, and don't play open-gate clips back on the camera: playback may crash or freeze it.

To go back to stock, pull the battery for 10 seconds. The power switch alone is not enough: on the ZV-E1 it leaves the camera half-applied, and the app will tell you so at the next Check.

Anything that talks to the camera asks for your Mac password, because macOS only hands a camera's USB connection to an administrator. The password goes once to macOS's own `sudo` and is not stored.

## How it works

- `Arcane Lantern Bridge.app` is the ready-made app, built from the source here.
- `Sources/main.swift` is the whole app (SwiftUI, one file).
- `runner.sh` runs one action of a kit (download, check, apply, put back, update) and writes everything to a log the app shows under **Show log**.
- `kit_check.py` decides whether a newer kit is one the app can drive.
- `reconnect_test.py` is a read-only test of whether the camera reconnects by itself between sessions.
- Kits and results live in `~/Library/Application Support/ArcaneLanternBridge/cameras/<camera>/kit`.

### Kit updates

The app answers the kit's questions for you (the firmware version, then a typed YES). A newer kit that asked something different would get the wrong answers, so the app never just takes the newest one. **Update kit** downloads it beside the current kit and switches only if all of this passes, with no camera involved:

1. it is still for the firmware the app expects;
2. it asks the same two questions, and still has the commands the app uses;
3. the kit's own practice run and self-test pass.

If anything fails, the current kit stays and the app says why. After an update, Apply locks again until a fresh Check says READY.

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
