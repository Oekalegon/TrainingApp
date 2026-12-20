# A personal grade-adjusted pace curve

Research note for **IOS-189** (written 2026-12-16). It follows the grade-adjusted pace design (IOS-142, IOS-181) and the
power zone estimates (IOS-180, IOS-186). **Status (2026-12-19):** the kit side is built: `PersonalGradeCostModel`, `GradeCostFitter` (TrainingKit#203), run steps from an activity, the weekly fits on the profile and `gradeCostModel(asOf:)` (TrainingKit#204). App side built so far (IOS-189): the weekly fit starts after every import (`MicroCycleViewModel.startGradeCostFitIfDue`, in a task of its own, so an import doesn't wait for it) and More ▸ Personal Information ▸ Grade Curve shows the curve in use against the standard one, the two scales over time with the minutes on steep ground each rests on, the lag and whether the latest fit was better. Grade-adjusted pace uses the curve in effect on a run's day (TrainingKit#206 for the forecasts and the pace bouts, TrainingApp for the pace card and the splits), so a run keeps its GAP when a later curve arrives, and nothing changes until two agreeing, better fits have been made. Each fit keeps the heart-rate error of the held-back runs for both curves (TrainingKit#207), and the Grade Curve screen shows them as "Heart Rate Error" (own against standard, and how much lower). The first fit on real runs (2026-12-20) showed noise: 409 min "on climbs" and a scale at the +20 % limit, because a watch barometer's wobble over a 50 m grade window reads as slope. The fit now reads grade over 150 m and never trusts a scale at the edge of its range (TrainingKit#208); the screen says so when that happens. The fit that first showed this was already stored, so every fit now carries the version of the fitting method (`GradeCostFitter.version`, 2 since the fix) and a fit of an older version is dropped and refitted on the next import (TrainingKit#210, #211), without a week's wait. Tested on made-up runs only; the numbers below are starting values.

The standard grade-cost curve (Minetti uphill, a fitted downhill) is the same for everyone. People differ, mostly on
steep climbs and on downhills. This note is about a small correction to the standard curve, fitted from the athlete's own
runs.

## Why not power and pace

Apple's running power is a model output: it is estimated from speed, grade (barometric altitude) and body mass, and the
algorithm isn't published. The athlete's own runs agree: about 71 W per m/s on the flat (roughly 1 J/kg/m, the textbook cost of running),
more uphill, less downhill. Fitting power against pace and grade would therefore recover Apple's grade factor, not the
athlete's physiology. It would also be tied to one power source (Garmin and Stryd are on other scales). Power stays out of
the GAP fit; it is used for the power zones only.

## The signal: heart rate, with its lag

Heart rate is the independent signal, since it is not computed from pace and grade. Its problem is the lag: it follows
effort with a delay of roughly 30–60 s on the way up and longer on the way down, so on rolling ground it always shows the
previous few hundred metres. Two ways to handle it:

1. **Long, even grades only.** Climbs or descents of 4 minutes or more at a nearly constant grade, the first 60–90 s
   dropped, heart rate read at the end. Clean, but it throws away most of a hilly run and covers few grades,
   especially downhill (where heart rate responds least).
2. **Model the lag (the main method).** Treat heart rate as a delayed, smoothed response to effort:
   `dHR/dt = (HR_steady(effort) − HR) / τ`, with τ separate for rising and falling effort. The effort is speed times the
   candidate cost factor of the grade. Fit, over a window of runs (say 12 weeks):
   - **an uphill scale** and **a downhill scale** applied to the standard curve (not a free-form curve). A scale stretches the factor's distance from the flat cost, `1 + (factor − 1) × scale`, so 1 is the standard curve and the flat cost stays 1;
   - **τ** (rising and falling);
   - the heart-rate-at-effort line (offset and slope), and a slow **drift** term for long runs.

   Every sample is used, including rolling terrain, and the lag is a fitted parameter. As built, the search starts from
   two fixed pairs of lags (not from the long even grades of method 1), and each run has its own offset taken out, since
   the day's heat, fatigue and caffeine move the whole run's heart rate.

A third signal without heart rate, the best 5 minutes uphill against the best 5 minutes flat, has no lag but needs
all-out efforts, which are rare. Not used.

## When to trust it

- **Judged by prediction.** The personal curve is used only if it predicts the recorded heart rate clearly better than the
  standard curve, on runs held back from the fit. Otherwise the standard curve stays.
- **Enough range.** Each scale is fitted only when there is enough time at its grades (for example at least 30 minutes
  above +4 % and at least 30 minutes below −4 %, over several runs). A scale without enough data stays at 1.
- **Bounded.** The scales are limited to 0.8–1.2. Showing them with their spread is still to do (Athlete tab). Heat, fatigue and caffeine move heart
  rate, so the result is a gentle adjustment and moves slowly (a refit weekly, a change only after two agreeing fits, as
  with the threshold power in IOS-187).
- **Runs and trail runs only**, as the standard model. No walking or hiking.

## What it changes

| Where | Change |
|---|---|
| **GradeCostModel** (IOS-181) | A `PersonalGradeCostModel` that wraps the standard one with the two scales. GAP everywhere (IOS-133, IOS-182, IOS-183, the power estimates in IOS-186) uses the one in effect for the run's date. |
| **Athlete tab** | The standard and personal curves side by side, the two scales over time, τ, and how many hours of data each rests on. |
| **Old activities** | Keep the GAP they were shown with: a run uses the curve in effect on its own day (decided, see below). |

## Decisions made while building

- **Old runs keep their GAP.** `AthleteProfile.gradeCostModel(asOf:)` gives the curve of the run's own day, so a new curve
  only applies from its date on.
- **When a curve takes effect.** On the date of the second of two fits in a row that were both better than the standard
  curve and whose scales are within 0.05 (it is their mean). Two fits in a row that were not better go back to the
  standard curve. A single odd week changes nothing.
- **Fits are local-only.** They are worked out from heart rate, so they stay out of the synced preferences like the body
  mass.
- **One lag per athlete** (rising and falling), not per effort level, to start with.
- **At most one fit a week**, from 12 weeks of runs with samples, off the main actor; a failed attempt (too few runs) is
  remembered until the app is relaunched.

## Still open

- Whether the heart-rate-at-effort line is shared with the power-at-heart-rate fit of IOS-186.
- How the fit does on real runs: the 3 % improvement, 30 minutes at ±4 %, the 0.8–1.2 range and the agreement of 0.05.
