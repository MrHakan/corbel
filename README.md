<p align="center"><img src="assets/icon.png" width="112" alt=""></p>
<h1 align="center">Corbel</h1>
<p align="center">The space around your Mac's notch, put to use.</p>

<p align="center">
  <a href="https://github.com/MrHakan/corbel/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/MrHakan/corbel?style=flat-square&color=111827"></a>
  <a href="https://github.com/MrHakan/corbel/actions/workflows/ci.yml"><img alt="CI" src="https://img.shields.io/github/actions/workflow/status/MrHakan/corbel/ci.yml?branch=main&style=flat-square&label=CI"></a>
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-111827?style=flat-square&logo=apple">
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/license-MIT-111827?style=flat-square"></a>
</p>

<p align="center"><img src="assets/home.png" width="760" alt="The open island with the current song, the next event and the weather"></p>

Corbel is a free, open source app that lives in the notch. Closed, it shows what's playing, a running timer or the
volume right beside the camera. Move the pointer there and it opens into a player, a file shelf, your clipboard history
and a few small tools. Move away and it's gone.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/MrHakan/corbel/main/install.sh | bash
```

This puts the latest release in `/Applications` and starts it. Needs macOS 14 or later, Apple silicon or Intel.

<details>
<summary>Install by hand</summary>

1. Download `Corbel.zip` from the [latest release](https://github.com/MrHakan/corbel/releases/latest) and move
   `Corbel.app` to `/Applications`.
2. Corbel isn't notarized by Apple, so clear the download flag once:
   `xattr -dr com.apple.quarantine /Applications/Corbel.app`
3. Open it.

</details>

## What it does

**Music.** Cover, seek bar and controls for whatever is playing, in any app that reports to macOS.

**Shelf.** Drag a file towards the notch and the shelf opens to catch it. Drag it out again wherever you need it, drop it
on AirDrop, zip a selection, make smaller copies of images or copy the text out of one. Your originals are never moved
or changed.

<p align="center"><img src="assets/shelf.png" width="760" alt="The shelf with four files, two of them selected"></p>

**Convert.** While you drag a file, the island offers the formats it can become. Drop it on one and the new file is saved
next to the original. Everything already on the shelf has the same choice under **Convert**. Images, documents, spreadsheets,
e-books, video, audio, archives and more.

<p align="center"><img src="assets/convert.png" width="760" alt="A dragged photo over the island, with JPG, PNG, WEBP, PDF and other formats to drop it on"></p>

The converting is done on your Mac by [Filee](https://github.com/KnifeLemon/Filee), a separate free program. Corbel uses the
one you have installed, or gets its own copy (about 140 MB) when you choose **Get Filee** in the settings. Video and audio
also need ffmpeg: `brew install ffmpeg`.

**Clipboard.** Text, links, colors, images and files you copied, with search and pins. History is kept in memory only and
is gone when Corbel quits. Copies that password managers mark as secret are skipped.

<p align="center"><img src="assets/clipboard.png" width="760" alt="Clipboard history with text, a link, a color and an image"></p>

**Tools.** A focus timer, keep awake, and a reminder to rest your eyes every 20 minutes.

<p align="center"><img src="assets/tools.png" width="760" alt="Focus timer, keep awake and eye breaks"></p>

**Keep awake.** For a while, until you turn it off, or by itself while a coding agent works on this Mac: Hermes, Claude Code,
Codex or Antigravity. **Non-stop** goes on with the lid closed, and the screen goes dark at the angle you pick while you close
it. Both are one press away in the top row of the island.

<p align="center"><img src="assets/awake.png" width="760" alt="The keep awake page: a MacBook from the side, with a handle for the angle where the screen goes dark"></p>

Closed, the Mac sleeps again when the last agent has been quiet for 10 minutes, when the battery is down to 10%, or when macOS
reports that it is too hot. Leave a closed, working Mac on a desk, not in a bag. Non-stop is new, so try it once before you
leave something important running.

**Battery.** See health, cycles and temperature, set the limit macOS charges to, and let charging wait while the battery is
hot. The limit appears where macOS offers one, the heat pause needs macOS 27.

<p align="center"><img src="assets/battery.png" width="760" alt="The battery page with charge limit and heat protection"></p>

**At a glance.** Volume, battery and audio output changes appear beside the camera. Calendar and weather are off until you
turn them on.

| Volume | Next event |
|---|---|
| <img src="assets/volume.png" alt="Volume level on both sides of the notch"> | <img src="assets/notice.png" alt="A meeting reminder with a Join button"> |

Displays without a notch get a slim floating handle that opens the same way.

<p align="center"><img src="assets/settings.png" width="760" alt="The settings, with a live preview of the island on top"></p>

## Shortcuts

| | |
|---|---|
| <kbd>⌃⌥N</kbd> | Open or close the island |
| <kbd>⌃⌥V</kbd> | Clipboard history, ready to search. <kbd>Return</kbd> copies the first match |
| <kbd>⌃⌥S</kbd> | Shelf |
| Two fingers down / up | Open / close, with the pointer on the island |

For scripts and launchers: `corbel://open?tab=shelf`, `corbel://close`, `corbel://timer?minutes=25`, `corbel://timer/stop`,
`corbel://settings`.

## Permissions and privacy

Corbel has no account, analytics or server. It works without any permission; two optional features ask for one:

| Feature | Permission |
|---|---|
| Replacing the macOS volume and brightness overlay | Accessibility |
| Next event | Calendars |

**Don't charge while hot** is the only part that needs an administrator password, once. macOS lets nobody but root stop
charging below 80%, so Corbel installs a small helper ([source](Sources/CorbelCharge/main.swift)). All it can do is hold the
battery at its current charge, put your limit back and remove itself. It runs only while charging is paused, and your limit
is back within seconds if Corbel quits or crashes. To remove it, turn the switch off and choose **Remove**, before you
delete Corbel.

**While agents work** looks at when an agent last wrote to its session folder, never at what it wrote. Hermes keeps a small
status file with the number of agents at work, and Corbel reads that. **Non-stop** needs no password. It uses the switch macOS
has for closed Macs on an external display, in a small process of its own ([source](Sources/CorbelLid/main.swift)) that puts
everything back when Corbel quits or crashes.

macOS may also ask before Corbel reads the clipboard; allow it for clipboard history.

It goes online in three cases: weather sends the coordinates of the city you picked to [Open-Meteo](https://open-meteo.com),
**Check Now** in the settings asks GitHub for the latest version, and **Get Filee** downloads the converter from GitHub.

## Build

The Command Line Tools are enough, Xcode isn't needed.

```bash
source scripts/env.sh      # picks an SDK that works without Xcode
swift test
scripts/build-app.sh       # build/Corbel.app
.build/debug/Corbel --snapshot shots   # draws every state with sample data
```

`CorbelCore` holds the logic that doesn't need a screen, `Corbel` the app, `CorbelCharge` the helper that pauses charging,
`CorbelLid` the one that keeps a closed Mac on. A new `VERSION` on `main` publishes a release.

## Credits

Since macOS 15.4 apps can't read Now Playing themselves. Corbel uses
[mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) by Jonas van den Berg (BSD-3-Clause) for that.
Files are converted by [Filee](https://github.com/KnifeLemon/Filee) by Myeonggu Kim (MIT), which runs as its own program.
[batt](https://github.com/charlie0129/batt) showed where macOS 27 keeps its charge limit.
[Sapphire](https://github.com/cshariq/Sapphire) and [Droppy](https://getdroppy.app) inspired the idea; Corbel shares no
code with any of the three.

[MIT](LICENSE)
