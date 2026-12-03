# Mac Motion

Built by hajorda.

A small macOS app that uses the motion sensor inside an Apple Silicon MacBook to tell whether the Mac is
still or moving, shows it live, and records the data.

## Build and run

```sh
sh scripts/build-app.sh
open "dist/Mac Motion.app"
```

No admin password is needed (tested on a MacBook Air M4, macOS 26.0.1).

```sh
swift test                                          # unit tests
"dist/Mac Motion.app/Contents/MacOS/MacMotion" --check   # read the sensor for 3 s
open "dist/Mac Motion.app" --args --demo            # fake data, separate database
```

## Using it

| Tab | What it does |
|---|---|
| Now | Live state, tilt, vibration and rotation over the last 60 s |
| Today | Still and moving totals, timeline, CSV export |
| History | Hours per day for 7 or 30 days, and an hour-by-hour map of movement |
| Record | Save labelled raw samples (about 50 per second), export or delete them; activity recognition |
| Settings | Launch at login, menu bar time, sensitivity, calibration, knock shortcuts, data cleanup, About |

⌘1–⌘5 switch tabs. Closing the window keeps measuring from the menu bar; quit from the panel or with ⌘Q.

## Knock shortcuts

Off by default. Knock two or three times beside the trackpad, then pause. A knock can start or stop a
recording, mute the sound, turn the display off or run one of your Shortcuts. Patterns need quiet around
them, so that typing is ignored; adjust the strength in Settings if it misses or misfires.

## Activity recognition

Record at least two activities with labels (30 seconds each at the very least, a few minutes is better)
and turn recognition on in the Record tab. It compares two-second windows with your own recordings
(nearest neighbours), entirely on the Mac. Accuracy is shown once each activity has two recordings,
and is measured on recordings that were held back from learning.

## Data

Still/moving history is kept forever unless you choose a shorter time in Settings. Recordings stay until
you delete them.

## Development

```sh
swift test
```

Sensor, detection, storage and learning live in `MotionCore`, which has no interface code and is
covered by tests.

## Menu bar

Click the icon for a panel with the live state, today's totals, **Record**, **Pause**, **Guard** and a gear that opens Settings.
The icon shows still, moving, paused, recording (red) and guard (shield).

- **Pause** switches the sensor off and ends any recording or guard.
- **Guard** arms after 5 seconds. Lifting or tilting the Mac, or shaking it for more than about a second,
  plays a sound and posts a notification until you disarm it. It is not theft protection: anyone can
  disarm it, a muted Mac stays silent, and nothing happens while the Mac sleeps (for example with the lid closed).
- **Launch at login** works best with the app in Applications: `sh scripts/build-app.sh --install`

Data lives in `~/Library/Application Support/MacMotion/`.

## Layout

- `Sources/MotionCore` – sensor reader, detector, SQLite storage
- `Sources/MacMotion` – SwiftUI interface
- `scripts` – app bundle and icon

## Limits

The sensor interface is not documented by Apple, so a macOS update can break it, and the app is not
suitable for the App Store. The report layout follows
[olvvier/apple-silicon-accelerometer](https://github.com/olvvier/apple-silicon-accelerometer).
Nothing is measured while the Mac sleeps.
