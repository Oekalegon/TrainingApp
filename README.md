# TrainingApp

Companion iOS app for [TrainingKit](https://github.com/Oekalegon/TrainingKit): a personal,
single-athlete viewer of training data read from HealthKit, with plans and preferences synced
through CloudKit (health data never goes through iCloud; completed workouts go to the Mac app directly over the local network). iOS 26+ on iPhone; a Mac planning app is being built
(macOS 26+, [`docs/design/mac-app.md`](docs/design/mac-app.md)).

It shows a rolling fitness trend (CTL/ATL/TSB) alongside a week-by-week view of completed and
planned activities, with an activity detail screen and an athlete account (heart-rate zones with where
each value came from, pace, personal information). Since 0.2.0 (MVP 2) you can plan workouts from a
library of running templates, or your own, and send them to the Apple Watch; completed activities link
to their plans and are compared with them; field tests and lab tests update your max heart rate and
lactate threshold after you confirm; and planned loads, durations and distances are forecast from what
you actually did before.
See [`docs/design/trainingApp-design.md`](docs/design/trainingApp-design.md) for the full design.

## Project layout

| Path | Purpose |
|---|---|
| `iOS/` | The iOS app target: `@main` App struct, entitlements, asset catalog. Thin glue only. |
| `macOS/` | The Mac planning app (target `TrainingMac`): `@main` App struct and entitlements; its screens are in `TrainingAppKit` (`Views/Mac`). A debug build run with the launch argument `-sampleData` uses made-up plans in memory. |
| `watchOS/` | The Apple Watch companion app (target `TrainingWatch`, bundle ID `org.oekalegon.trainingapp.watchkitapp`): records a run with `HKWorkoutSession`. See [`docs/design/watch-app.md`](docs/design/watch-app.md). |
| `TrainingWatchKit/` | Local Swift package shared by the iOS and watchOS apps: the athlete's heart-rate zones and upcoming planned workouts as the watch needs them, their transport over WatchConnectivity, the watch's caches, short text for a workout's steps and the zone colours. `swift test`-able on its own. |
| `Tools/` | Developer scripts, e.g. `replay-gpx.py` for playing a GPX track into a simulator. |
| `TrainingAppKit/` | Local Swift package with the app's views and view models, shared across platforms. Depends on `TrainingKit` as a remote SPM dependency (overridden to the local sibling checkout automatically when you open `TrainingApp.xcworkspace` — see below), so it's `swift test`-able independent of Xcode. |
| `project.yml` | [xcodegen](https://github.com/yonaskolb/XcodeGen) spec for `TrainingApp.xcodeproj`, which is generated, not committed. |
| `TrainingApp.xcworkspace` | Combined workspace: `TrainingApp.xcodeproj` plus a sibling reference to the `../TrainingKit` checkout, so you can edit the package and the app together. Committed — this is authored, not generated. |
| `Config/Local.xcconfig` | Committed base build config (currently just `CODE_SIGN_STYLE = Automatic`) that optionally includes `Local.Secrets.xcconfig`. |
| `Config/Local.Secrets.xcconfig` | **Not committed** — your own `DEVELOPMENT_TEAM`. Copy from `Local.Secrets.xcconfig.example`. Without it, simulator builds still work fine (ad-hoc "Sign to Run Locally"); you only need it to run on a physical device or archive for TestFlight. |

## Getting started

Requires `TrainingKit` checked out as a sibling directory (`../TrainingKit` relative to this repo).

```bash
brew install xcodegen   # if not already installed
cp Config/Local.Secrets.xcconfig.example Config/Local.Secrets.xcconfig   # then fill in your Team ID
xcodegen generate
open TrainingApp.xcworkspace
```

Opening the workspace (not the bare `.xcodeproj`) is what makes Xcode use your local `TrainingKit`
checkout instead of fetching the remote dependency — edit either project and both see the change
immediately. Run `xcodegen generate` again after pulling changes to `project.yml` — since signing
now comes from `Config/Local.xcconfig` rather than being baked into the generated project, your
Team ID survives every regeneration instead of getting wiped out.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for the branching strategy and CI requirements.
