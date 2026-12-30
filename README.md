<p align="center"><img src="assets/icon.png" width="112" alt=""></p>
<h1 align="center">Snip</h1>
<p align="center">Screenshots and screen recordings from the Mac menu bar.<br>Small, native and private.</p>
<p align="center">
  <a href="https://github.com/Shrishesha4/snip/releases"><img alt="Release" src="https://img.shields.io/github/v/release/Shrishesha4/snip?include_prereleases&color=f0a23b&labelColor=17181a"></a>
  <a href="LICENSE"><img alt="MIT licence" src="https://img.shields.io/badge/licence-MIT-f0a23b?labelColor=17181a"></a>
  <img alt="macOS 15.2 or newer" src="https://img.shields.io/badge/macOS-15.2%2B-f0a23b?labelColor=17181a">
</p>

![Snip's selection on a made-up desktop: an area with handles, its size, and what Return does](assets/select.png)

| Shortcut | What it does |
|---|---|
| ⌘⇧4 | Screenshot of an area. Drag to capture one, press Space to pick a window, Esc to cancel. |
| ⌘⇧3 | Screenshot of the whole screen |
| ⌘⇧5 | Record: drag an area, click a window, or press Return for the whole screen. Press again to stop. |

- **It remembers the last area.** The next ⌘⇧4 shows it again. Pull its edges or corners to resize it, drag its middle to
  move it, and press Return or double-click to capture. Drag beside it for a new one, or press ⌘⇧4 again to clear it.
- **Open menus stay in the picture.** You choose on a still picture of the moment you pressed ⌘⇧4.
- **Straight to the clipboard and to a folder.** Everything is copied and saved in `~/Pictures/Screenshots`.
- **Small files.** Screenshots are saved as AVIF and recordings as HEVC, made by the Mac's own encoder. JPEG, PNG and
  H.264 are in the menu for places that don't accept those.
- **Sound** from the Mac or the microphone, if you want it.
- **Nothing leaves your Mac.** Snip has no network code, no account and no tracking.

> [!NOTE]
> This is a beta. It has been tested on one Mac with one display, so please report what doesn't work on yours.

## Install

You need a Mac with Apple silicon and macOS 15.2 or newer.

1. With [Homebrew](https://brew.sh):

       brew install --cask shrishesha4/tap/snip

   Without it, download `Snip-<version>.zip` from [Releases](https://github.com/Shrishesha4/snip/releases), unpack it and move
   Snip to your Applications folder.
2. Open it. macOS refuses the first time, because Snip isn't notarized by Apple. If you trust it, go to System Settings,
   Privacy & Security, and choose **Open Anyway** next to Snip.
3. Allow Snip under Screen & System Audio Recording when macOS asks, then open it again.
4. Turn off macOS's own shortcuts, or both will answer: System Settings, Keyboard, Keyboard Shortcuts, Screenshots.

You can also [build it yourself](CONTRIBUTING.md#build). It takes a few seconds and needs only Apple's command line tools.

To remove it, run `brew uninstall --cask snip`, or quit Snip and move it to the Trash. Your screenshots stay where they are.

## Settings

They are in the menu.

| Setting | Choices |
|---|---|
| Image Format | AVIF (smallest), JPEG, PNG |
| Video Format | HEVC (smallest), H.264 |
| Sound in Recordings | None, the Mac, the microphone |
| Start at Login | On after the first start |

A screenshot is always copied as a PNG, so it pastes anywhere, whatever format is saved. A recording is copied as a file.
A window is recorded as the area it covers when you click it. The recording doesn't follow it if it moves.

## From a terminal

For scripts and coding agents. It prints the path of the file and leaves the clipboard alone.

    Snip shot x,y,width,height [avif|jpeg|png]
    Snip record x,y,width,height seconds [hevc|h264] [none|mac|microphone]

`Snip` is `/Applications/Snip.app/Contents/MacOS/Snip`, or just `snip` if you installed it with Homebrew. Areas are in points from the main display's top left corner.
Here macOS asks for the permission of the terminal, not of Snip.

## If something is wrong

**It looks allowed in System Settings, but Snip still says it isn't.** macOS ties the permission to the app's signature.
After changing to a build with another signature, clear the old approval, open Snip again and allow it when asked:

    tccutil reset ScreenCapture fyi.shesha.snip

**⌘⇧4 opens macOS's own screenshot.** Turn its shortcuts off, as in step 4 above.

**Another app can't open the picture.** Choose JPEG under Image Format.

Anything else: [open an issue](https://github.com/Shrishesha4/snip/issues/new/choose).

## More

[Contributing](CONTRIBUTING.md) · [Changes](CHANGELOG.md) · [Security](SECURITY.md) · [Code of conduct](CODE_OF_CONDUCT.md)

Snip is free software under the [MIT licence](LICENSE).
