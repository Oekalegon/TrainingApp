# Grade-adjusted pace

Research note for **IOS-142** (written 2026-12-14). It covers the models in use, the recommended model, what it needs
from the data, what it changes and the tickets that build it. **Built so far:** IOS-181 (the model, the grade series and `GradeAdjustedPace` in TrainingKit, and the app's elevation card on the kit's grade series). The rest is still to build.

**Grade-adjusted pace (GAP)** is the pace on flat ground that takes the same effort as the pace actually run on a
slope. A 6:00/km stretch up a 6 % climb then reads as about 4:23/km GAP, and can be compared with a flat run.

## The models in use

| Model | Basis | Downhill | Open? |
|---|---|---|---|
| **Minetti et al. 2002** | Oxygen uptake of 10 runners on a treadmill from −45 % to +45 % | Full energy saving: cost lowest at about −20 %, half the flat cost | Yes, a published polynomial |
| **Strava, 2013** | Built on Minetti-style energy cost, and depends on pace | The same strong downhill credit (factor about 0.5 at −18 %) | Described in their blog, no formula |
| **Strava, 2017 ("improved GAP")** | Heart rate on about 6 million runs: GAP is the flat pace held at the *same heart rate* | Much smaller benefit: factor 0.88 at its lowest, about −9 %, and back to 1.0 by −18 % | Described in their blog and patent US 11,623,121, no formula |
| **Garmin** | Not published. A live data field that uses the barometric altimeter | Not published | No |
| **Stryd** | Not a GAP. Running power includes the work of climbing, so power on a hill is already "adjusted" | Power falls downhill | No |
| **Rules of thumb** | About 12–15 s/km slower for every 1 % uphill, and back about half of that downhill | Half the uphill cost | Yes, but only for gentle grades |
| **Tobler, Naismith** | Hiking speed by slope | Fastest at about −5 % | Yes, but for walking and hiking |

Minetti's energy cost of running, in J/kg/m, with `i` the grade as a fraction (0.10 is 10 %):

```
C(i) = 155.4 i⁵ − 30.4 i⁴ − 43.3 i³ + 46.3 i² + 19.5 i + 3.6
```

On the flat this is 3.6 J/kg/m. Running cost per metre barely depends on speed, so the **cost factor** `f(i) = C(i) / C(0)`
turns a pace on a slope into a flat pace that takes the same energy:

```
GAP speed = actual speed × f(i)        GAP pace = actual pace ÷ f(i)
```

Why not Minetti alone? It credits a descent with the full energy it saves. Runners don't collect that credit,
because braking on the legs (eccentric work), footing and nerve set the speed downhill, not the heart and lungs.
Strava moved away from it for that reason, and their heart-rate model is the one runners now expect.

## Recommendation

**A model of our own, built from the published anchors:**

- **Uphill (grade ≥ 0):** Minetti's cost factor. It is the only published curve, and on climbs it matches what the
  heart and lungs do.
- **Downhill:** a curve through Strava's published 2017 points: 1.0 on the flat, lowest at 0.88 at −9 %, and
  back to 1.0 at −18 %. A parabola does this: `f(i) = 1 + 14.81 · i · (i + 0.18)`. Steeper than −18 %, the factor
  stays 1.0: no credit and no extra cost, since how fast someone can run down there depends on the terrain.
- **Limits:** the grade is clamped to ±30 %. Steeper than that is scrambling or stairs, and neither study covers it.
- **Runs only:** running and trail running. Walking and hiking would need Minetti's walking curve or Tobler's, and rides
  have power. Both are left for later.
- **Behind a protocol (`GradeCostModel`)** so that IOS-172 can swap in a curve fitted to the athlete's own runs.
  The fixed curve above is its starting point.

The factor, and what an actual pace of 5:00/km on that grade reads as GAP:

| Grade | Minetti | Recommended | 5:00/km reads as |
|---:|---:|---:|---:|
| +20 % | 2.50 | 2.50 | 2:00 |
| +15 % | 2.06 | 2.06 | 2:26 |
| +10 % | 1.66 | 1.66 | 3:01 |
| +6 % | 1.37 | 1.37 | 3:39 |
| +3 % | 1.17 | 1.17 | 4:16 |
| 0 % | 1.00 | 1.00 | 5:00 |
| −3 % | 0.85 | 0.93 | 5:21 |
| −6 % | 0.72 | 0.89 | 5:36 |
| −9 % | 0.62 | 0.88 | 5:41 |
| −12 % | 0.55 | 0.89 | 5:36 |
| −15 % | 0.51 | 0.93 | 5:21 |
| −18 % | 0.49 | 1.00 | 5:00 |
| −25 % | 0.56 | 1.00 | 5:00 |

**Uncertainties:**

- The uphill side may be too generous. Minetti measured energy on a treadmill, while Strava's 2017 model fitted heart
  rate. Their uphill curve isn't published, so it can't be compared here. IOS-172 corrects the curve from the athlete's
  own runs, and that is where this gets checked.
- Strava (2013) also found that the adjustment depends on pace, with slow runners gaining less on climbs. That is left out
  of the first version.

**Can a curve be fitted from the athlete's own runs instead?** Yes, and that is IOS-172. The method follows Strava's:
take the pace at like heart rate on each grade, relative to the flat, and leave out the first minutes of a run
(heart-rate lag), pauses and steady-state breaks such as intervals. It needs a fair amount of hilly running before
it beats the standard curve, so the standard curve comes first.

## What the data needs

- **Altitude:** `Activity.elevationSamples` (IOS-127), the route's altitude averaged over 5 s windows. On the Watch
  this is the location altitude written into the route. The Watch's barometric totals (`RecordedElevation`) are kept
  apart and aren't a series. Courses get heights from the Mac (IOS-163, Copernicus GLO-30), which is smooth
  enough already.
- **Grade:** the grade over 50 m of horizontal distance, never across a pause, as the elevation card does (IOS-130).
  That code lives in the app (`ActivityElevation`). It **moves to TrainingKit**, since the pace history and the
  course estimates need it too. Over less than 10 m the grade reads as 0, as it does now.
- **Where it applies:** pieces between speed samples, each with the grade around its middle. A stretch's GAP is
  its time over its *equivalent flat distance*, `Σ dᵢ · f(gradeᵢ)`, never the average of the per-sample GAPs, which
  would weight slow stretches wrongly.
- **Without altitude** (treadmill, indoors, a manual entry) there is no GAP and the pace stands as run. A treadmill's
  incline isn't recorded.
- **Noise:** 5 s averaging and a 50 m window keep a barometer or GPS wobble of a metre or two below about 2–4 % of
  grade, where the factor is close to 1 anyway. A jump over a pause is already cut off.

## What it changes

| Where | Change |
|---|---|
| **Splits card** (IOS-133) | On hilly runs (≥ 10 m climbed per km): a GAP column next to the pace, and a second bar chart of each split's GAP under the pace bars, on an axis that holds both. A split bar's opacity is where its figure sits on the pace chart's axis, for the pace bars and the GAP bars alike, so a faster GAP is more opaque than a slower pace. |
| **Pace card** (IOS-133) | On hilly runs, after the best efforts: an "Average Grade-Adjusted Pace" figure and the GAP line on the pace chart's time axis, over one range shared with the pace chart (the pace chart's, widened at the fast end to hold the GAP line, and capped at 10 min/km for a run), so the two lines are as high or low as they are against each other (decided 2026-12-16 in place of a dashed second line on the pace chart). Also on the pace detail screen. |
| **Planned workout card** (IOS-138, IOS-141) | No GAP column in the interval table (decided 2026-12-16): the table has no room for a fifth column at larger text sizes, and a hill rep's target is judged on the actual pace anyway. The GAP chart on the pace card shows what the hills cost. |
| **Best efforts** (IOS-139) | No change. A best effort is what was actually run, on that ground. No "GAP best efforts". |
| **Pace history** (`PaceHistory`) | The zone samples learn from the equivalent flat distance, so a hilly easy run no longer makes the forecasts of flat runs slower. The step observations too. Runs without altitude are unchanged. |
| **Course estimates** (IOS-170) | The other way round: on a course, a step's flat pace from the pace history is slowed (or sped up) by `f(grade)` per piece of the course. |
| **Intensity classification** | Phase 4 ("pace as structure evidence") uses GAP for finding bouts, so hill reps look like reps. It was already listed as a follow-up there. |
| **Watch** | No live GAP for now: the Watch's altitude series is noisy in real time, and the run screens have no field for it. |

## Tickets

- **IOS-181** (TrainingKit) `GradeCostModel` and the standard curve above. The grade series moves from the app's
  `ActivityElevation` into TrainingKit. An activity's equivalent flat distance and GAP for any stretch (whole run,
  split, step), with tests against the table above.
- **IOS-133** (App, done 2026-12-16) GAP on the pace card and in the splits. Not in the planned workout card's
  interval table: it has no room for another column.
- **IOS-182** (TrainingKit, done 2026-12-17) `PaceHistory` learns from the equivalent flat distance of runs with
  altitude. No rebuild is needed: the history is recomputed from the activities on every refresh.
- **IOS-170** (exists) Course estimates, using IOS-181's curve the other way round.
- **IOS-183** (TrainingKit, done 2026-12-18) Intensity classification phase 4 finds bouts by GAP. Reps of at least 15 s
  with at most 30 s of rest between them form one set, so 10 × 20 s with 20 s rest is a hard day while 8 s sprints with 5
  minutes of rest stay easy.
- **IOS-172** (exists) The athlete's own curve, through `GradeCostModel`.

## Decisions (2026-12-14)

- **When GAP shows:** only on hilly runs, those that climbed at least 10 m per km on average. On flat runs GAP is
  almost the pace itself and would only add noise.
- **Split colours:** they stay by actual pace. On a hilly run the GAP graph is shown as well (the dashed line on the
  pace chart), so the effort can be read next to the colours.
- **Walking and hiking:** no GAP for now; runs and trail runs only.

## The athlete's own curve (IOS-189, 2026-12-19)

The standard curve above is the default. When the athlete's own scales of it have been fitted from heart rate and confirmed
by two agreeing weekly fits, `AthleteProfile.gradeCostModel(asOf:)` returns the curve in effect on a run's day, and every
grade-adjusted figure uses it: the pace card and the splits, the pace history behind the forecasts, and the pace bouts of
the intensity classification. A run keeps the curve of its own day. See `personal-gap-curve.md`.

## Sources

- Minetti A.E. et al., *Energy cost of walking and running at extreme uphill and downhill slopes*, J Appl Physiol 93
  (2002) 1039–1046, [open-access PDF](https://iris.unibs.it/retrieve/ddc633e4-3c03-4e2e-e053-3705fe0a4c80/Minetti%20JAP%202002.pdf)
- Strava Engineering, [Improving Grade Adjusted Pace](https://medium.com/strava-engineering/improving-grade-adjusted-pace-b9a2a332a5dc) (2013)
- Strava Engineering, [An Improved GAP Model](https://medium.com/strava-engineering/an-improved-gap-model-8b07ae8886c3) (2017)
- [Strava support: Grade Adjusted Pace](https://support.strava.com/hc/en-us/articles/216917067-Grade-Adjusted-Pace-GAP)
- [Reverse-engineering Strava's Grade Adjusted Pace](https://aaron-schroeder.github.io/reverse-engineering/grade-adjusted-pace.html)
- [Garmin Forerunner 945 manual, data fields](https://www8.garmin.com/manuals/webhelp/forerunner945/EN-US/GUID-5176B6E4-F272-4437-BDA7-85B31231CB3E.html)
- Patent [US 11,623,121](https://patents.google.com/patent/US11623121), Strava, GAP from aggregate heart-rate data
