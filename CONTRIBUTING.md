# Contributing

Thanks for wanting to make this better. This app runs code that writes to a camera's memory, so a few rules keep it safe.

## Ground rules

1. **The kits run unchanged.** The app downloads a kit and runs its own scripts. Don't patch a kit, skip its checks, or answer a question it asks in a way the user did not confirm.
2. **Test without a camera first.** The app has demo modes that show every screen with sample data and run nothing:

   ```bash
   ZVE1_DEMO=idle "build/Arcane Lantern Bridge.app/Contents/MacOS/ArcaneLanternBridge"
   ```

   Modes: `idle`, `ready`, `confirm`, `run`, `replug`, `movie`, `checking`, `done`, `notready`, `update`, `updating`, `updatefail`, `updated`, `new`. Add `ZVE1_SNAPSHOT=/path/file.png` to save a picture of the window and quit.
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

- **FX2:** newer FX2 kits ask "NTSC or PAL". The app needs a way to ask the user and pass `--ntsc` or `--pal`.
- **Other cameras:** the A7S III, FX3, FX30, FX6 and A6700 kits have not been run on a camera through this app. Reports are welcome.
- **A7 IV and A7C II:** their kits use different launchers (4K and 5.7K variants) and are not in the app yet.
- **Clip checker:** read the newest clips off the card and flag any that came out letterboxed.

## Reporting a problem

Open an issue with your camera, firmware, macOS version, and the text from **Show log**. The log does not contain your password. If the problem is with what a kit does on the camera, report it in that kit's repository instead.
