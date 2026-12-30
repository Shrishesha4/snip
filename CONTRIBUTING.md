# Contributing to Snip

Bug reports, ideas and pull requests are welcome. For anything bigger than a fix, please open an issue first, so nobody
builds something that doesn't fit.

## What fits

Snip takes screenshots and records the screen, quickly and with small files. It stays a small native app: Swift, Apple's
own frameworks, no packages to install, and nothing that uses the network.

## Build

You need a Mac with Apple silicon, macOS 15.2 or newer, and Apple's command line tools (`xcode-select --install`). Xcode
isn't needed.

    ./certificate.sh     # once, see below
    ./build.sh           # makes build/Snip.app

Quit Snip before you replace an installed copy.

macOS gives the screen recording permission to an app with a certain signature. `certificate.sh` makes a certificate for
your Mac in `~/Library/Application Support/snip-signing`, and `build.sh` signs with it. Every build then counts as the
same app and keeps its permission. Without it you must allow Snip again after each build. Keep that folder private.

## Where things are

| File | What it does |
|---|---|
| `Sources/App.swift` | Menu, shortcuts, recording state |
| `Sources/Picker.swift` | Choosing what to capture or record |
| `Sources/Shot.swift` | Screenshots, with ScreenCaptureKit and macOS's `screencapture` |
| `Sources/Recorder.swift` | ScreenCaptureKit into the hardware encoder |
| `Sources/Store.swift` | Compression, file names, clipboard |
| `Sources/Settings.swift` | What the menu can change |
| `Sources/main.swift` | Starts the app, or runs a terminal command |

## Good to know

- **The still picture comes first.** The selection takes the keyboard, and that closes open menus. So ⌘⇧4 takes a picture
  of every display before it shows anything, and the chosen area is cut from it.
- **Whole points only.** With half points `screencapture -R` adds a pixel.
- **`SCScreenshotManager.captureImage(in:)` needs macOS 15.2.** Capturing with a display filter works on older versions,
  but leaves out the thin rim around windows and is slower.

## Before you open a pull request

There are no automatic tests yet. Please try what your change touches, and say in the pull request what you tried:

- ⌘⇧4: a new area, resizing, moving, Return, double-click, Space and a window, Esc
- ⌘⇧4 with a menu open: the menu is in the picture
- ⌘⇧3 and ⌘⇧5, and that the result pastes and is in `~/Pictures/Screenshots`

Keep to one change per pull request and match the code around it. Your contribution is published under the
[MIT licence](LICENSE).

## Making a release

1. Set `version` in `build.sh` and add it to `CHANGELOG.md`.
2. Run `./build.sh release`. It makes `build/Snip-<version>.zip`.
3. Tag the commit `v<version>` and attach the zip to a GitHub release. Mark alphas and betas as pre-releases.
4. Put the output of `./cask.sh` into `Casks/snip.rb` of the Homebrew tap.

Releases must be signed with the same certificate each time, or everyone has to allow Snip again.
