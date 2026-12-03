# Maps from the Mac (MVP4-106)

**Status:** proposed 2026-12-03. The route (direct from the iPhone) is chosen; nothing is built.

## Need

The iPhone should have maps for the places where the athlete trains, without choosing or building them. Building on the phone was
too slow and is gone (MVP4-105). The Mac builds and holds the maps.

## Why the Mac asks the phone

- Activities don't sync: TrainingKit keeps them in the local-only store (MVP2-131), because App Store guideline 5.1.3(ii) forbids
  health information in iCloud.
- A Mac can't read Health (`HKHealthStore.isHealthDataAvailable()` is `false` on macOS 27.2).
- So the phone, which has the workouts, talks to the Mac **directly over the local network**. Nothing goes through iCloud.

## What goes between them

The phone sends only **which map blocks it wants**: tiles of zoom 8, areas of very roughly 100 km. No routes, times or other
workout data leave the phone. The Mac answers with each block's size and date, and the phone fetches the ones it lacks.

A north-western Europe set on the Mac (709 blocks, 21 GB) has a median block of 9 MB and a largest of 1 GB. The blocks round
Utrecht are about 50 to 500 MB. So the phone shows the sizes before the first download of a block, and asks before a big one.

## The parts

1. **TrainingKit: where a workout was.** The HealthKit import reads the workout's route (`HKWorkoutRoute`) and sets
   `Activity.geographicBounds`, which no imported activity has today. This needs one more read permission
   (`HKSeriesType.workoutRoute()`), and a one-time pass over the workouts already imported, since the anchored import won't return
   them again. Indoor workouts have no route and ask for nothing.
2. **GeoMapKit: the transfer.** A small library target for both ends: the Mac announces itself with Bonjour, the phone connects,
   asks for blocks and downloads them, resuming a broken download. Connections are encrypted and need a pairing code, shown by the
   Mac and entered on the phone once: others on the same network must get nothing.
3. **The Mac side.** Serves blocks from a folder of blocks. A block it doesn't have is built there (as
   `geomapkit build-region --tiles` does, from Geofabrik), and offered when it is ready.
4. **TrainingApp: the phone side.** Works out the blocks from the activities' bounds, and under Athlete ▸ Maps gets the missing
   ones from the paired Mac: when the app is opened on the same network, and on a button. They join the one map (MVP4-104). Needs
   the local network permission (`NSLocalNetworkUsageDescription`, `NSBonjourServices`).

Build order: 1, then 2 with 3, then 4.

## Limits

- The Mac must be running and both on the same network. Nothing downloads in the background in the first version.
- A zoomed-out view over many single blocks reads their base cells (the set's coarse levels are not sent in the first version).

## To decide

- **The Mac side's form:** a command (`geomapkit serve <folder>`), quickest to build; or a menu bar app that starts at login.
- Whether blocks of zoom 8 are small enough for the phone, or the Mac should cut smaller ones round the workouts.
- How far back workouts count (all of them, or the last years).
