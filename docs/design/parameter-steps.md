# Sensible parameter values (MVP2-163, with MVP5-166)

Asked for 2026-12-05. A workout template's parameters offered far too much detail: a long run of 12.32 km makes no sense,
it is 12 or 13 km. The steps should grow with the value and depend on the kind of workout.

## Decided (2026-12-12)

- **Durations** move in the steps of TrainingKit's `ParameterGrid` (MVP5-155) for every kind of workout: 5 s under 1 min,
  30 s to 5 min, 1 min to 10 min, 5 min to 100 min, then 10 min. Most runs are by time.
- **Long runs go by distance**, and move by **1 km** from 3 km up (12, 13, 14 km), not the grid's 5 km from 10 km. Every
  other kind's distances keep the grid (50 m, 100 m, 400 m, 800 m, 1 km, 5 km).
- **MVP5-166 is built with it:** the planned-workout sheet's sliders, on the iPhone and the Mac, move along the grid.
- **The template editor snaps too:** a parameter's default and range land on the same grid.

## Built

- **TrainingKit:** `ParameterGrid` takes the kind (`WorkoutKind`, MVP2-162): `step(at:unit:kind:)`,
  `values(in:unit:kind:)` and `snapped(_:unit:kind:)`. For `.long` a distance of 3 km or more steps by 1 km, with no
  5 km band; every other kind (and the old calls without a kind) is as today. `WorkoutRanker` lists each template's
  values on its kind's grid and the plan generator snaps a work distance with its session type's kind, so a ranked or
  generated workout and the sheet offer the same values.
- **App, sliders:** a parameter's slider runs over the grid's values inside its range (one notch per value, as the steps
  are not even), instead of the even `sliderStep`. The lower and upper ends of the range and the template's default are
  always offered, even when not on the grid (a range of 7.5 to 20 min offers 7:30, 8, 9, 10, 15, 20 min; an 8-second
  sprint keeps its 8 seconds), so nothing in a template becomes unreachable. A new plan starts on the nearest offered
  value; a plan already made keeps its values (a 12.32 km run stays so) until its slider is moved, which then lands on
  the grid.
- **App, editor:** when a default or a range end is typed, it snaps to the grid of the template's kind as the field is
  left (`WorkoutTemplateDraft.Parameter.snapped`). A range whose ends snap to the same value is reported by the editor's
  checks, as before. Changing the template's kind afterwards doesn't move values already typed; the slider still offers
  them as ends or default.
- **Miles:** the grid is in metres; an athlete using miles sees 1 km steps written in miles (12.4, 13.0 mi). A mile grid
  is left for later.

## Build

1. TrainingKit: the kind-aware grid, tests, the ranker and the generator passing the kind.
2. App: the sliders on the grid values (iPhone and Mac), snapping in the sheet's view model, snapping in the editor;
   tests; docs; TODO.md (MVP2-163 and MVP5-166; also tick IOS-163 and IOS-165, merged in #317 and #318).
