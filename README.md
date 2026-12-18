![BlankSound](screenshots/banner.svg)

<p align="center"><b>Desktop audio processing for Sony 1000X, AirPods and other headphones</b></p>
<p align="center"><a href="README.ru.md">Русский</a> · <a href="https://github.com/tbhworld/BlankSound/releases/tag/v0.3">Release notes</a> · <a href="#build-from-source">Build from source</a> · <a href="https://github.com/tbhworld/BlankSound/issues">Report an issue</a></p>

## Download BlankSound 0.3

<p align="center">macOS 15+ on Apple silicon · Experimental builds for Windows and Linux</p>

<p align="center">
  <a href="https://github.com/tbhworld/BlankSound/releases/download/v0.3/BlankSound-0.3-macos-arm64.zip"><img width="32%" src="screenshots/download-macos.svg" alt="Download BlankSound · macOS · ARM64 · ZIP"/></a>
  <a href="https://github.com/tbhworld/BlankSound/releases/download/v0.3/BlankSound-0.3-windows-x64.zip"><img width="32%" src="screenshots/download-windows.svg" alt="Download BlankSound · Windows · x64 · ZIP"/></a>
  <a href="https://github.com/tbhworld/BlankSound/releases/download/v0.3/BlankSound-0.3-linux-x64.tar.gz"><img width="32%" src="screenshots/download-linux.svg" alt="Download BlankSound · Linux · x64 · tar.gz"/></a>
</p>

<a href="https://github.com/tbhworld/BlankSound/tree/stats"><img width="100%" src="https://raw.githubusercontent.com/tbhworld/BlankSound/stats/downloads.svg" alt="Application downloads by platform, stars and forks"/></a>

<p align="center"><sub>App downloads across all stable releases · <a href="https://github.com/tbhworld/BlankSound/actions/workflows/readme-stats.yml">Refreshed every 3 hours</a> · <a href="https://github.com/tbhworld/BlankSound/releases/download/v0.3/SHA256SUMS.txt">SHA-256</a></sub></p>

**New in 0.3** · [AirPods controls](#airpods), eight AirPods AutoEQ profiles and Studio processing for other headphones. Switch between noise cancellation and ambient sound, adjust headphone EQ and compare **36 Studio presets** with your own mix. Try **Hi-Fi** for everyday listening, **Velvet** for softer vocals or **Crystal** for detail. Audio stays on your computer.

![WH-1000XM6 in midnight blue, Studio on macOS in demo mode](screenshots/macos.png)

## Installation

| Platform | Download | First launch |
|---|---|---|
| **macOS 15+** · Apple silicon | [Download ZIP](https://github.com/tbhworld/BlankSound/releases/download/v0.3/BlankSound-0.3-macos-arm64.zip) | Move `BlankSound.app` to a writable Applications folder. Ad hoc signed, no Apple notarization. |
| **Windows** · x64 | [Download ZIP](https://github.com/tbhworld/BlankSound/releases/download/v0.3/BlankSound-0.3-windows-x64.zip) | Extract the whole folder and open `BlankSound.exe`. Experimental, unsigned build. |
| **Linux** · x64, glibc | [Download tar.gz](https://github.com/tbhworld/BlankSound/releases/download/v0.3/BlankSound-0.3-linux-x64.tar.gz) | Extract the archive and run `./blanksound` inside the folder. Experimental build. |

## What works where

| | macOS 15+ · Apple silicon | Windows x64 and Linux x64 |
|---|---|---|
| Interface | SwiftUI and AppKit | Electron, native C helpers |
| Language | Settings → RU / EN | RU / EN in the top bar |
| Audio engine | C, Core Audio and Accelerate | Same C filters, portable FFT and miniaudio |
| Studio | 36 presets, A/B, graphic and parametric EQ, per-ear tuning, reference matching, convolution | Same preset data and effects at 48 kHz |
| Other apps | System audio tap and per-app mixer | Explicit virtual device routing |
| AirPods controls | Listening modes and battery data via macOS | Experimental. BlueZ on Linux and a separate NTPods service on Windows |
| Sony controls | Bluetooth, headphone EQ, ANC, ambient sound, model-dependent options | Experimental RFCOMM adapter, ANC, ambient sound, EQ and selected switches |
| Extras | Sound ID, phrase assistant, menu bar, widget, shortcuts, profiles | Local file player and two saved banks. No Sound ID, assistant or per-app mixer |
| Validation | Earlier builds used physical XM5 headphones. This build passed automated DSP and UI checks | Cross-compiled. Playback and Bluetooth need testing on native systems |

The app recognizes MDR-1000X, WH-1000XM2 through XM6 and WH-1000XX. Actual controls depend on firmware and the capabilities reported by a paired device. WH-1000XX has no measurement profile in this build.

## AirPods

**macOS** · Select AirPods in Mac Sound settings. Open Sound for battery levels, estimated listening time and modes available through macOS. For wired and USB headphones, open Devices and select Current Mac output in the headphones menu.

**AirPods on Windows and Linux (experimental)** · Connect in Bluetooth settings, then choose your model in Headphones → Studio profile. BlankSound shows charge and listening modes when reported by the headphones. These controls have been tested with simulated devices. Studio EQ works independently.

- **Linux** · Use **Find AirPods** → **Connect**. Requires BlueZ with `bluetoothctl` and an available Bluetooth Classic L2CAP channel. Close other AirPods controllers first.
- **Windows** · Use **Connect via NTPods** with a running local [NTPods service](https://github.com/arctumn/ntpods/blob/main/windows/README.md) that provides the L2CAP receive pipe. BlankSound includes no drivers. Keep Windows security protections enabled.

![AirPods 4 ANC controls in the desktop app with simulated device data](screenshots/airpods.png)

## Headphone preview

Drag the headphones to rotate them. Double-click to reset the angle. A swatch changes the local preview and is remembered separately for each model. Shapes and colors are approximations. On macOS, click the device name in demo mode to switch models. On Windows and Linux, use Headphones → Studio profile while disconnected with playback stopped. The profile also sets the AutoEQ model.

## First listen

**macOS.** Quit any other running copy of BlankSound first. Select your headphones in Sound settings and open BlankSound. Allow Bluetooth for device control. In Studio, select Hi-Fi, turn on processing and allow system audio access if requested. Processing starts off and stops when the output changes. [Detailed macOS guide in Russian](macos/README.md).

**Windows and Linux.** Extract the whole archive. Launch BlankSound.exe or run `./blanksound` as a regular user on a graphical Linux desktop with glibc. Use Audio to choose an output, then open a WAV, MP3 or FLAC file. This works independently of the Bluetooth control connection. For Sony controls, pair in system settings, close other Sony controllers, then choose Headphones → Refresh → Connect. Linux uses BlueZ tools including bluetoothctl and sdptool.

<details>
<summary>Preview the Windows and Linux interface</summary>

![Desktop client, captured on the development Mac](screenshots/desktop.png)

[Setup and audio routing in English and Russian](desktop/Start.txt)
</details>

For audio from other programs, use the system mixer to send the source app to a virtual playback device. On Windows this requires a separate virtual cable. Route the source to CABLE Input and select CABLE Output in BlankSound. On Linux, use Audio → Create virtual output with pactl and PulseAudio or pipewire-pulse, then route the source app to BlankSound. Select a physical output in BlankSound and start monitoring. Restore the source route when finished. BlankSound requests removal of the temporary Linux output on normal exit.

## Hearing the difference

The **headphone EQ** only changes when you apply your edits to the headphones. A software confirmation checks the device reply. The **Studio EQ** changes the local audio immediately while processing is active. Original bypasses Studio effects with volume matching. The limiter and the headphone's own settings remain active.

**Sony EQ compensation** is off by default. To enable it, open Studio → Main → Sony on Mac or Studio → Equalizer on Windows and Linux. Your preference survives preset changes, edits, A/B switching, reconnects and restarts. This setting leaves the EQ on the headphones unchanged.

Studio → Pro → EQ on Mac, or Studio → Equalizer on the desktop client, contains **Direct EQ**. It is on by default. This excludes the ten graphic bands from automatic compensation for overlapping Sony boosts. When Sony EQ compensation is off, Direct EQ has no effect. The limiter and compensation for other effects are independent of this switch.

## Updates

Versions 0.1 and 0.2 can update directly to 0.3. If your build has no update controls, install 0.3 manually. BlankSound checks GitHub Releases shortly after launch and every 12 hours by default. It verifies an Ed25519 signature, downloads a newer build for your platform and checks its SHA-256 digest. **You choose when to restart.** Keep the original application or folder name in a writable location.

Open **Settings** on macOS or **↻ 0.3** on Windows and Linux to check manually or disable automatic updates. [How releases are verified](update/README.md).

## Build from source

All platforms require **Go 1.25 or newer** for the update helper. Run `(cd update && go test ./... && go vet ./...)` from the repository root to test it.

On an Apple silicon Mac with full Xcode and Python 3.9+ installed, run the following from the repository root.

```sh
cd macos
./test.sh
./build.sh Build Release
```

The app is written to macos/Build/BlankSound.app. Use `./build.sh QA QA` to build an isolated demo without the Bluetooth connection or system audio tap. Use `QA/BlankSound.app/Contents/MacOS/BlankSound --demo --capture --settings --switch-language` to test language switching in that build.

To cross-compile from macOS or Linux, install Python 3.10+, curl, a C compiler and Node.js 24. The packager downloads pinned Electron 45.7.0 and miniaudio 0.11.23 files into desktop/.cache and verifies SHA-256 before use. A local Zig 0.14.1 executable can be passed via `--zig /path/to/zig` instead of installing its Python package.

```sh
python3 -m venv .venv
. .venv/bin/activate
python -m pip install ziglang==0.14.1
node --test desktop/tests/*.test.cjs
bash desktop/tests/dsp.sh
python desktop/build.py --target windows
python desktop/build.py --target linux
python desktop/tests/player.py desktop/.cache
python desktop/tests/pods.py
```

Archives appear in desktop/dist. The [build workflow](.github/workflows/build.yml) uses separate runners to test the binaries. It creates workflow artifacts on manual runs, pull requests and version tags. It has no release or deployment step.

The portable client reads a checked-in export of the Swift preset catalog. After changing presets, regenerate it on macOS with Bash or zsh.

```sh
swiftc -parse-as-library desktop/catalog.swift macos/Sources/{Language,Hardware,XM5,Engine4,Mix,Signature}.swift -o /tmp/blanksound-catalog
/tmp/blanksound-catalog > desktop/app/catalog.json
```

## Privacy and credits

The app processes audio in memory. It stores preferences locally. File analysis reads the selected local audio. Studio does not save a recording. Update requests go to GitHub and include the app version in the user agent. They contain no audio, Bluetooth addresses or listening history. The Bluetooth helpers use [Windows Bluetooth sockets](https://learn.microsoft.com/en-us/windows/win32/bluetooth/bluetooth-and-connect) and [BlueZ service discovery](https://manpages.debian.org/bookworm/bluez/sdptool.1.en.html). Packaging follows [Electron application distribution](https://www.electronjs.org/docs/latest/tutorial/application-distribution).

BlankSound is independent of Sony and Apple. Headphone images, reference implementations and measurement data are credited in the [macOS notices](macos/Resources/Notices.txt) and [desktop notices](desktop/app/Notices.txt). Desktop archives include Electron and Chromium license files. The update helper includes the [Go license](update/GO-LICENSE.txt). Those notices apply to their respective components. No project-wide license for original BlankSound code has been selected.
