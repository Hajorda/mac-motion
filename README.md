<div align="center">

<img src="docs/icon.png" width="128" alt="Mac Motion icon">

# Mac Motion

**Your MacBook can feel movement. This menu bar app shows you what it feels.**

**[Download for Mac](https://github.com/Hajorda/mac-motion/releases/latest/download/Mac-Motion.dmg)** · [Website](https://hajorda.github.io/mac-motion/) · [Install](#install)

[![CI](https://github.com/Hajorda/mac-motion/actions/workflows/ci.yml/badge.svg)](https://github.com/Hajorda/mac-motion/actions/workflows/ci.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift-SwiftUI-F05138?logo=swift&logoColor=white)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

<img src="docs/screenshots/now.png" width="620" alt="The Now tab: an animated shape rippling while the Mac moves, above live vibration and rotation charts">

</div>

Mac Motion reads the motion sensor inside Apple Silicon MacBooks, tells whether the Mac is still or
moving, and turns that into charts, shortcuts and a little guard dog. No admin password, no account,
and your data stays on your Mac.

## Features

| | |
|---|---|
| 🟢 **Live motion** | Still or moving, tilt, and 60 seconds of vibration and rotation, with a shape that breathes and ripples |
| 📊 **Today and history** | Timeline, totals, 7 and 30 day charts and an hour-by-hour map |
| ✊ **Knock shortcuts** | Double or triple knock to record, mute, turn the display off or run a Shortcut |
| 🧠 **Activity recognition** | Learns typing, lap or carrying from your own labelled recordings, on device |
| 🛡️ **Guard mode** | Sounds an alarm when your Mac is lifted, tilted or shaken |
| ⏺️ **Recorder** | Labelled raw data at about 50 samples per second, exported as CSV |
| 🧹 **Data control** | Storage use, history retention and one-click deletion |
| 📌 **Menu bar** | A compact panel with pause, record, guard and launch at login |

## Screenshots

The screenshots show made-up data. Retake them with `sh scripts/make-screenshots.sh`.

| Today | History |
|---|---|
| <img src="docs/screenshots/today.png" alt="Today tab with totals, a timeline and the latest periods"> | <img src="docs/screenshots/history.png" alt="History tab with hours per day and an hourly movement map"> |
| **Record and recognise** | **Menu bar panel** |
| <img src="docs/screenshots/record.png" alt="Record tab with activity presets, training progress and recordings"> | <div align="center"><img src="docs/screenshots/panel.png" width="290" alt="Menu bar panel with live state, today's totals, record, pause and guard"></div> |

## Install

You need an Apple Silicon MacBook with a motion sensor and macOS 14 or newer. It has been tried on one
machine: a MacBook Air M4 with macOS 26.

### Download

1. Download [Mac-Motion.dmg](https://github.com/Hajorda/mac-motion/releases/latest/download/Mac-Motion.dmg), open it and drag **Mac Motion** onto Applications.
2. Open the app and choose **Open** when macOS asks about a downloaded app. It is signed and notarized by Apple.

### Build from source

This needs Xcode or its command line tools.

```sh
git clone https://github.com/Hajorda/mac-motion.git
cd mac-motion
sh scripts/build-app.sh --install
open "/Applications/Mac Motion.app"
```

`--install` replaces any earlier copy in Applications. Leave it out to build into `dist/` only.

Does your Mac have a usable sensor? This reads it for three seconds:

```sh
"dist/Mac Motion.app/Contents/MacOS/MacMotion" --check
```

No MacBook sensor? Try the interface with fake data:

```sh
open "dist/Mac Motion.app" --args --demo
```

## Using it

**Tabs** (⌘1 to ⌘5): Now, Today, History, Record, Settings. Closing the window keeps measuring from the
menu bar.

**First launch** opens a short guide: sensor check, calibration and a knock test. You can show it again
from About in Settings.

**Calibrate** again in Settings if your desk changes.

**Knock shortcuts** are off by default. Knock two or three times beside the trackpad, then pause. Patterns
need quiet around them so that typing is ignored; adjust the strength if it misses or misfires.

**Activity recognition** needs at least two labelled activities, 30 seconds each at the very least; a few
minutes is better. Record each twice to see an accuracy figure, measured on recordings held back from
learning. It compares two-second windows with your own recordings (nearest neighbours).

**Guard mode** is not theft protection: anyone at the Mac can disarm it, a muted Mac stays silent, and
nothing is detected while the Mac sleeps, for example with the lid closed.

## How it works

```
IMU (about 200 Hz) → 50 Hz samples → Detector ─→ still / moving ─→ SQLite
                                   ├→ KnockDetector ─→ shortcuts
                                   ├→ Activity classifier ─→ "Looks like: typing"
                                   └→ GuardMonitor ─→ alarm
```

| Folder | Contents |
|---|---|
| `Sources/MotionCore` | Sensor, detection, storage and learning, with no interface code |
| `Sources/MacMotion` | SwiftUI app and menu bar panel |
| `Tests` | Unit tests: `swift test` |
| `scripts` | App bundle, icon and disk image (`sh scripts/make-dmg.sh`) |
| `docs` | [Website](https://hajorda.github.io/mac-motion/), served by GitHub Pages, and screenshots |

## Privacy

Everything is stored in `~/Library/Application Support/MacMotion/`. None of it is sent anywhere. The only
network request is **Check for updates**, which asks GitHub for the latest version when you press it.
History is kept until you delete it or choose a shorter retention; recordings stay until you delete them.

## Limits

Apple does not document this sensor interface, so a macOS update can break it, and the app is not suitable
for the App Store. Knock and activity detection depend on your desk and habits and may need tuning.

## Credits

Built by **hajorda** ([ablt.dev](https://ablt.dev)). The sensor report layout follows the research in
[olvvier/apple-silicon-accelerometer](https://github.com/olvvier/apple-silicon-accelerometer).

## License

[MIT](LICENSE)
