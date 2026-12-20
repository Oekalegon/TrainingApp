# Power zones from heart rate, pace and power

Research note for **IOS-180** (written 2026-12-14). It covers how power, heart rate and pace can be linked to find a
threshold power, how that threshold can follow the athlete's fitness over time, and the tickets that build it.
**IOS-180 is built (2026-12-18):** the dated threshold per sport and power source, the zones, the field (More ▸ Power
Zones) and the coloured power card. IOS-184 (the source of an activity's power) is built too. The estimates are built up to IOS-187 (2026-12-19): the per-activity efforts (IOS-185), the estimator (IOS-186), and the
weekly series with the automatic threshold (IOS-187). After every import the app runs the update: a new dated estimate entry is written when the last
two weekly estimates are good and both more than 3 % from the threshold in effect, in the same direction. A test under
90 days old is never replaced, nor is a threshold from the last 14 days (so a figure just typed in has time to prove
itself; a typed-in figure older than that can be replaced). With no threshold yet, the first is written once two weekly
estimates agree within 3 %. **Power Progress (IOS-188, 2026-12-19):** More ▸ Personal Information ▸ Power Progress shows, per sport and power
source, a point a week over about half a year: the threshold power the estimates chose, the power at the top of
heart-rate zone 2 (the aerobic line), and for running the watts per m/s. A week without enough runs leaves a gap.
**Decoupling (IOS-188):** on the power detail screen of an activity of an hour or more with heart rate, a "Heart Rate
Drift" section gives the efficiency (mean power over mean heart rate) of the first half and the second after the first
10 minutes, and the percentage lost. Under 5 % on a long easy run is a good sign; it only means something on a steady
run.

**W/kg (IOS-188):** the body mass is read from Apple Health (two years, one reading a day; readings older than that stay from earlier reads; kept in the local-only
profile like the height) when the profile refreshes after an import. The mass used for an activity is the latest reading
on or before its day, so an old run's W/kg doesn't change with today's weight. The power card gets a caption ("3.4 W/kg
average · 68 kg"), the detail screen a "Watts per Kilogram" section (average, normalized, body mass), and Power Progress
a "Threshold per Kilogram" graph. Without a body mass none of these show. Body mass is a new Health read type, so an
existing install is asked for it the next time Health access is requested (More ▸ Apple Health).

Power zones need one number per sport: a **threshold power**. Cycling calls it FTP (functional threshold power), running
calls it CP (critical power). Both are the highest power that can be held for a long time (roughly 30–60 minutes) without
tiring quickly. The zones are fractions of it.

## The question

The athlete profile already knows two thresholds:

- **Heart rate:** the lactate threshold heart rate (LTHR) in `HeartRateZoneSettings`, from a field test, a lab test or
  typed in.
- **Pace:** the threshold pace in `PaceModel`, dated in `paceHistory`.

Since IOS-128 every run from the Watch also has power (`Activity.powerSamples`, 5 s windows). So the question is not
"how do we test for threshold power" but "what do the heart rate, the pace and the power of the runs already done say
about it", and how that answer changes from month to month.

## The methods in use

| Method | Needs | Who uses it | Weak spot |
|---|---|---|---|
| **20-minute test × 0.95** | One all-out 20 min effort | Coggan, TrainingPeaks, most cycling apps | Needs a dedicated test; the 0.95 differs between people |
| **Critical power model** `P(t) = CP + W′ / t` | Best efforts of about 3 to 20 minutes, all-out | Golden Cheetah, WKO, Stryd (running), intervals.icu | Only right when the efforts were truly maximal |
| **Power-duration curve over a window** | The best mean power for each duration over the last ~90 days | Stryd (auto CP: 90 days, the last 30 count fully, older runs less and less), intervals.icu (eFTP) | Falls when no hard efforts were done; Stryd says it needs a max effort near 10 and near 20 minutes |
| **Power at threshold heart rate** | Steady stretches with both power and heart rate | Coaches by hand; the basis of TrainingPeaks' efficiency factor | Heart rate lags, drifts with heat and duration; needs a known LTHR |
| **Power per speed** (running only) | Power and speed on flat ground, plus a threshold pace | Stryd's "running effectiveness" (speed ÷ power per kg) | Needs flat ground or a grade correction; useless on a bike |

The usual zone sets, as fractions of threshold power:

| Running (Stryd, 5 zones) | | Cycling (Coggan, 7 zones) | |
|---|---|---|---|
| 1 Easy | 65–80 % | 1 Active recovery | < 55 % |
| 2 Moderate | 80–90 % | 2 Endurance | 56–75 % |
| 3 Threshold | 90–100 % | 3 Tempo | 76–90 % |
| 4 Interval | 100–115 % | 4 Threshold | 91–105 % |
| 5 Repetition | 115–130 % | 5 VO₂max | 106–120 % |
| | | 6 Anaerobic | 121–150 % |
| | | 7 Neuromuscular | > 150 % |

## What the athlete's own runs show

A first look at three recent runs on Strava, which carry the Apple Watch's running power (read by eye from 100 to 300
samples per run; these are rough readings, not a fit):

| Run | Stretch | Power | Speed | Heart rate | Watts per m/s |
|---|---|---:|---:|---:|---:|
| Long run, 6 Dec (flat, 15 km) | the steady middle | ~200 W | 2.75 m/s (6:04/km) | 137–141 | ~73 |
| Fast finish, 8 Dec | flat part, early | ~210 W | 3.0 m/s | 138–144 | ~70 |
| Fast finish, 8 Dec | last 15 min, +3–5 % | 270–280 W | 2.9–3.2 m/s | 161–167 | (uphill) |
| 4×4, 19 Nov | the reps, mostly −3 % | 230–250 W | 3.5–3.8 m/s | rising to 163–170 | ~66 |

Three ways to a threshold from this:

- **Power at threshold heart rate:** about 205 W at 140 bpm and about 270 W at 165 bpm, so roughly 2.6 W per beat. If
  the LTHR is about 165 (the top of zone 4 on Strava), threshold power is about **265–275 W**.
- **Power per speed × threshold pace:** about 71 W per m/s on the flat. Strava's pace zones (from a 3:43 marathon) put
  threshold speed at about 3.5–3.6 m/s, which gives about **250–255 W**.
- **Power-duration curve:** the hardest sustained efforts are 4-minute reps and the 15-minute fast finish. Nothing was
  all-out, so a CP fit would come out **too low**. Strava's own estimate, 160 W, is a cycling FTP from this same
  running power and is far too low: the athlete runs easy at 200 W.

**What this shows:** the athlete's training is mostly easy running, a few short hill reps and the odd 4×4, as most
plans are. A method that needs maximal efforts will underestimate; the heart-rate and pace links work from ordinary
runs. Grade matters a lot: Apple's running power counts the work of climbing, so uphill power at a given heart rate reads
higher than on the flat, and the downhill 4×4 reps lower.

## Recommendation

**Three estimates, made from the runs themselves, and shown side by side:**

1. **Power at threshold heart rate** (the default, every sport with power and heart rate). From the last 6 weeks, take
   *steady stretches*: at least 3 minutes where power varies little, after the first 10 minutes of a run (heart-rate
   lag), not across a pause, and for running only on ground flatter than ±2 % (or, once IOS-181 is in, any grade, using
   the grade correction). Per stretch: its mean power and the mean heart rate from 60 s after it starts. Fit power
   against heart rate (a straight line, weighted by duration) and read the power at the LTHR that was in effect.
   - **Only within reach:** if the highest steady heart rate in the data is more than 10 bpm below the LTHR, the line is
     being stretched too far. Then this estimate is marked uncertain, not given as the answer.
   - **Drift:** long easy runs drift upwards in heart rate at the same power (aerobic decoupling). Stretches after 75
     minutes are left out, so a long run doesn't drag the line down.
2. **Power per speed × threshold pace** (running only). From the same flat (or grade-corrected) stretches: the median
   watts per m/s. Times the threshold speed from the dated `PaceModel`. A cross-check that needs no heart rate.
3. **Critical power from the power-duration curve** (every sport). The best mean power for 3, 5, 10, 20 and 30 minutes
   over the last 90 days, with full weight for the last 30, fitted to `P(t) = CP + W′ / t`. Only used when at least two
   of those efforts were **maximal**: the heart rate at the end of the effort reached the LTHR or more. Otherwise it is
   shown as a lower bound (the threshold is at least this).

**Which one counts:** a valid critical power wins (it is a measured effort). Else the power at threshold heart rate.
For running, if estimate 2 is more than 8 % away from the chosen one, the athlete sees both, since one of the
thresholds (LTHR or pace) is likely out of date. Every estimate keeps its inputs, so the app can say "from 23 steady
stretches in 9 runs, 128–162 bpm".

**Per sport and per power source.** Running power from an Apple Watch, a Stryd pod and a Garmin are not on the same
scale: there is no agreed definition of running power, and Garmin's, for one, reads well above Stryd's. An Apple Watch can also record cycling power from a
power meter. So a threshold belongs to a sport, and estimates only use power from the same kind of source.

### Progression over time

- **A weekly estimate.** Every week (and after a new activity with power), the three estimates are worked out again
  for that day and stored as a dated series. That series is the progression: it is cheap, since each activity's steady
  stretches and best efforts are stored once.
- **The zones don't jump with each estimate.** A new dated threshold entry is written automatically when the chosen
  estimate has moved more than 3 % and stayed there for two weekly estimates. Old activities keep the zones that were in effect on
  their date, as with heart rate (IOS-122).
- **What to show on the Athlete tab** (with MVP7's "RHR / MaxHR / LTHR over time"):
  - **Threshold power** over time, with the source of each point (estimate, test, typed in).
  - **Power at a fixed heart rate**, the aerobic fitness line: the fitted power at, say, the top of heart-rate zone 2.
    It rises as easy running gets more economical, even in a base phase with no hard sessions, and it is the most
    sensitive of the three.
  - **Watts per m/s** for running: the running economy line. It should stay fairly flat; a change points at a new watch,
    new shoes or a change in body weight rather than fitness.

### The link back to heart rate and pace

The same fit says something about the other two thresholds:

- If power per speed is stable but the power at LTHR keeps rising, the **threshold pace** is likely too slow.
- If power at a fixed heart rate rises while the power-duration curve stays flat, aerobic fitness is growing and
  the hard end isn't being trained (or tested).
- A run's **decoupling**: the power-to-heart-rate ratio of its second half against its first. Under 5 % on a long easy
  run is the usual sign that the aerobic base is good for that duration. It comes free with the steady stretches.

These are worth showing, but proposing a new LTHR or threshold pace from power is left for later: it would chase its own
tail.

## What the data needs

- **Power:** `Activity.powerSamples` (IOS-128), 5 s windows. Fine for stretches of minutes and for 3–30 minute best
  efforts; too coarse for W′ from sprints, which isn't needed.
- **Heart rate:** the existing series, shifted by 60 s at the start of each stretch for lag.
- **Grade:** for running, the grade series that moves into TrainingKit with IOS-181. Until then, flat stretches only.
- **The source of the power:** not stored today. HealthKit gives the source of each sample (the Watch, or a power
  meter app); the activity needs to keep which one it was.
- **Weight:** only for W/kg, not for the zones. Read from HealthKit's body mass, the value nearest each activity's date.
- **Without power:** nothing changes. Old runs without power simply don't count.

## What it changes

| Where | Change |
|---|---|
| **Athlete profile** | A dated threshold-power history per sport (like `heartRateZoneHistory`), each entry with its source: typed in, a test, or an estimate. |
| **Power card and detail screen** (IOS-131) | Coloured by zone, with time in zone, like heart rate's. |
| **Athlete tab** | The threshold power and its estimates, and the three progression lines. |
| **Activity** | Its steady stretches (power, heart rate, speed, grade) and its best mean power per duration, worked out once and stored, with a backfill. |
| **Workouts and the Watch** | Nothing yet. Power as a step target is its own later ticket. |

## Tickets

- **IOS-180** (TrainingKit, App, exists, narrowed) A dated threshold power per sport on the athlete profile, with its
  source; Stryd's five zones for running and Coggan's seven for cycling; the power card and detail screen coloured by
  them, with time in zone. A field to type it in.
- **IOS-184** (TrainingKit) The source of an activity's power (Watch, power meter, other) from HealthKit, kept on the
  activity, with a backfill.
- **IOS-185** (TrainingKit) Per activity: its steady stretches (mean power, heart rate from 60 s in, speed, grade) and its
  best mean power for 3, 5, 10, 20, 30 and 60 minutes, with the heart rate at the end of each. Stored and backfilled like
  best efforts (IOS-139).
- **IOS-186** (TrainingKit) `PowerThresholdEstimator`: the three estimates for a sport on a day, the choice between them,
  and their inputs and confidence. Tests against made-up runs with a known threshold.
- **IOS-187** (TrainingKit, App) The weekly estimate series, and a new dated threshold written automatically when the
  estimate has moved more than 3 % for two weeks, unless a more reliable value (a fresh test) is in effect.
- **IOS-188** (App) The Athlete tab: threshold power over time, power at a fixed heart rate, watts per m/s; decoupling on
  long runs in the activity sheet.

Order: IOS-180 and IOS-184 first (zones from a typed-in threshold work on their own), then IOS-185, IOS-186, IOS-187,
IOS-188.

## Decisions (2026-12-14)

- **Per sport and power source:** a threshold for each sport *and* each kind of power source (Apple Watch, Stryd,
  power meter), since running power from different devices isn't on one scale. Estimates use only power from that
  source. IOS-184 (the source of an activity's power) is therefore needed before IOS-180's zones can be coloured.
- **W/kg:** the body mass is read from Apple Health, and W/kg is shown on the power card and in the progression graphs.
  The mass on each activity's date is used, so the W/kg of old runs doesn't change with today's weight.
- **The aerobic line:** the power at the top of heart-rate zone 2, as it was on each date.
- **Apple's watts follow weight (found 2026-12-20, IOS-189):** Apple works running power out from pace, grade and body mass,
  so losing weight lowers every watts graph although fitness is unchanged or better. Power Progress therefore also shows
  the aerobic power and the watts per m/s per kilogram, and, for running, the **speed at the top of zone 2** (a line of
  flat speed against heart rate, TrainingKit#209), which follows aerobic fitness whatever the weight or watch.
- **Paces, not speeds, and the best paces (2026-12-20, IOS-189):** every running graph of speed is written as a pace and drawn in
  the pace colour (blue; pink is for power), faster higher up. Snow and cold slow easy running at a fixed heart rate, so
  the heart-rate based lines understate fitness in winter. Power Progress therefore also shows the **best 10 km and 5 km
  pace**: the fastest stretch of that distance inside any run of the last six weeks, a point a week (TrainingKit#212,
  from the stored best efforts). It needs no power or heart rate, and isn't a race: a fast finish counts.
- **Updates by itself** (changed from "ask first" the same day): once the estimate has moved more than 3 % and stayed
  there for two weekly estimates, the app writes a new dated threshold without asking. It doesn't overwrite a more
  reliable value, such as a fresh test, ranked as `LactateThresholdSource` ranks heart rate. The change shows in the
  threshold history on the Athlete tab, and a threshold typed in afterwards takes its place.


## Sources

- Stryd help, [Critical Power](https://intercom.help/stryd/en/articles/6879345-critical-power) and
  [What is Critical Power](https://blog.stryd.com/2021/08/04/what-is-critical-power/)
- [New Stryd auto-CP calculation](https://the5krunner.com/2019/07/10/new-stryd-auto-cp-calculation/), the5krunner (2019)
- intervals.icu, [Power curve](https://www.intervals.icu/features/power-curve/) and the forum thread on
  [modelling the power curve](https://forum.intervals.icu/t/model-power-curve/1007/2)
- DC Rainmaker, [Apple running changes](https://dcrainmaker.com/2023/03/apple-running-changes.html) (Apple Watch running
  power)
- Monod H., Scherrer J., *The work capacity of a synergic muscular group*, Ergonomics 8 (1965) 329–338 (critical power)
- Allen H., Coggan A., *Training and Racing with a Power Meter* (FTP and the seven power zones)
