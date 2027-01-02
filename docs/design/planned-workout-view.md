# The Planned Workout view (IOS-166 to IOS-169)

**Status:** direction and choices agreed 2026-12-13. Built: IOS-166 to IOS-169 (2026-12-13, "As built" below). Builds on the activity screen
(`activity-sheet.md`, IOS-117 to IOS-137) and on courses (`courses.md`, IOS-156 to IOS-165).

## Need

`PlannedWorkoutDetailScreen` is still a grouped `Form`: a row with the sport's symbol, name and date, an "Apple Watch"
warning, an "Expected" section, the full step cards, the course's map and Elevation sections (IOS-158), and a red Delete
button at the bottom, with a pencil to edit. The activity screen next to it now has a picture at the top that fades into
black, a details grid and compact cards that open their detail screens. The planned workout should look like it: the
same design, with less to show, since nothing has been recorded yet. With a course, the map and the elevation profile
are the point of the screen.

## Scope

- The iPhone. The views are built in TrainingAppKit and reuse the activity screen's parts (`ActivityHeader`,
  `ActivityHeaderBackdrop`, `ActivityDetailsGrid`, `ActivityFigure`, the card headers), so the Mac can take them up with
  IOS-135. The Mac's inspector is not changed here.
- Pushed as now (IOS-117), on black, with the cards dark grey.
- The edit sheet (`PlannedWorkoutSheet`) is not changed.

## Layout

From top to bottom, each part left out when it has nothing to show:

1. **The picture.** With a course: the course's map, fading into the black below it as an activity's route does
   (`ActivityHeaderPicture.route`, the course line in the route's orange with the green start and red end). A tap opens
   the course's full map (`CourseMapScreen`). The race-day workout shows the race's course when it has none of its own
   (`courses.md`). Without a course: the sport's symbol on the workout's intensity colour (decided 2026-12-13), as an
   activity without a route. The intensity comes from the steps, as the workout's card has it (IOS-101).
   The map follows the same rules as the activity's header: a picture without labels or park borders, never downloads
   from here, and the line on a plain background when the blocks aren't on the phone ("Map not downloaded yet", IOS-160).
   The map type is automatic by the clock, as for other maps that aren't of an activity.
2. **The title**, with the place above it (the town at the course's start, as for an activity; none without a course),
   the sport and venue under it in the intensity colour, and the day (a plan has a day, no time).
   **Tags** as chips: the tag the plan would give a linked activity (Long Run, Race, Recovery, Workout; IOS-120).
3. **The weather forecast line** (IOS-169), where the activity has its weather line. See below.
4. **The Apple Watch banner**, only when the workout can't go on the Watch (MVP2-122): the reason, in an orange card
   like the overlap banner, under the title.
5. **The details grid**, under "Expected": duration, distance and load first, then climb. A forecast or estimate is
   grey, as the planned figures on the activity's planned workout card are, with the basis ("From your paces of …") in
   the grid's footnote where the activity has its load footnote. **Climb** is the course's ascent, in elevation brown
   (decided 2026-12-13); without a course or heights it is left out.
6. **Steps** (IOS-167; decided 2026-12-13): a card with the intensity profile across the top and a compact table of the
   steps under it (step, duration or distance, target), a repeated block's steps once under "Repeats × 5" (IOS-173). A tap on the card pushes its
   detail screen: one row per step, repeats unfolded, with the profile staying in view while the rows scroll and a tapped
   step highlighted on it, as the activity's planned workout detail does (IOS-126).
7. **Elevation**: the course's profile against distance (`CourseElevationCard`, IOS-157) with its climbs and
   descents, in the activity's card style; a tap pushes `CourseElevationDetailScreen`. A drawn course keeps the heights'
   credit under it (IOS-163). The separate map card goes, since the map is the picture at the top.
8. **Expected time in zones** (IOS-168; decided 2026-12-13): the planned time in each heart-rate zone, in the zone
   colours of the heart rate card, as a bar per zone with its time and share, like the activity's zones table.

A course this phone doesn't have says so in a line where the Elevation card would be ("This course isn’t on this
device."), and the top falls back to the sport's picture.

## The ⋯ menu

Decided 2026-12-13: the actions move into a ⋯ menu, as on the activity screen (IOS-119), replacing the pencil and the
red button at the bottom.

- **Edit…** opens `PlannedWorkoutSheet` as the pencil does now.
- **Delete**, behind the same confirmation; it pops the screen.

Later actions (move to another day, send to the Watch now, attach a course) can join it.

## Expected time in zones

- A step with a heart-rate target counts in its zone. A step with a pace or power target counts in the zone the
  intensity profile gives it (the mapping the cards already use, IOS-106). A step with neither (an open warm-up, a
  rest) counts under "No target", shown last in grey.
- The time of a distance step is its forecast from the athlete's paces, as the Expected duration is, so the card is
  marked as a forecast when any step is.
- The zones are today's, since the workout is still to come.
- Left out when no step has a target.

## The weather forecast

Asked for 2026-12-13; the questions were settled the same day:

- **Source.** WeatherKit is the obvious one (Apple's, on the device's own framework), but it sends a location to Apple.
  The app has so far kept everything about the athlete's routes off third parties (courses, `courses.md`). Decided:
  WeatherKit, sending only the place rounded to about 1 km.
- **Where**: the course's start. Without a course (decided 2026-12-13): the start of whichever came last before today,
  the athlete's last outdoor activity or the last planned workout with a course. No location permission is needed:
  the place always comes from the athlete's own data. Without either, no forecast.
- **When**: for a workout that isn't set indoors, within the forecast's range (about ten days). Decided 2026-12-13: a
  run is outdoors unless its venue is set to indoor (`Venue.indoor`, treadmill or track); a workout without a venue
  counts as outdoors, so it gets a forecast.
  The day's forecast, with its high and low, since a plan has no time.
- **Shown** as the weather line (the condition's symbol, temperature, humidity), and wind when the source has it, which
  matters more for a plan than afterwards. "Forecast" in small type under it.
- Fetched when the screen opens, at most once an hour per workout; nothing shown when it fails or there is no network.

## As built (IOS-166)

- `PlannedWorkoutDetailScreen` is a `List` with `ActivityHeader` and `ActivityHeaderBackdrop`, as the activity screen. The
  header waits until the course has been read, so the name doesn't jump from the sport's picture to the map. A course
  without a map on this device (no maps), or one this device doesn't have, shows the sport's picture.
- The place is looked up with `ActivityPlaceNames` under where the course starts (APP-88; under the course's id until
  then, which kept the old town when the start was moved).
- The map is dark by the clock (`MapType.isNight(at:)`, read when the screen opens), as the Map tab's.
- The tags are the ones a linked activity would get (`TrainingModel.tags(chosen:linkedPlanID:…)`).
- The grid is `ActivityDetailsGrid` with the title "Expected": Duration, Distance, Load, Ascent
  (`PlannedWorkoutDetailViewModel.figures(summary:ascentMeters:)`), and the forecast basis and "Load is an estimate."
  in its footnote. The grid now draws every estimated figure grey, so an activity's estimated load is grey too.
- The Watch banner is an orange-tinted row ("Not on Apple Watch" and the reason) under the title.
- The steps are still the full step cards until IOS-167. The Elevation card has the course's name in its footer; the
  separate map card is gone, and a tap on the header opens `CourseMapScreen`.
- The pushed map and elevation screens still draw the standard map, as before.

## As built (IOS-167)

- The Steps card replaces the full step cards: `PlannedProfileStrip` (the bars of `IntensityProfile` in full colour,
  as tall as the level is hard) over a Step / Goal / Target grid. A repeated block's steps are a row each with "× 5"; a
  short bar in the level's colour, as tall as the level, starts each row. The goal is coloured by what ends the step
  (time yellow, distance blue, open green), as on the step cards. "Steps ›" in the header; a tap pushes the detail.
- `PlannedStepsDetailScreen`: the profile pinned above the list (as the activity's charts in IOS-126), one row per
  step with "2 of 5"; a tap highlights the step's stretch and fades the rest. The rows are read live from the view
  model, so an edit shows.
- A step's stretch comes from `IntensityProfile.plannedSteps`, which times and levels each unfolded step as the profile
  does (`PlannedStepTable`), so the highlight matches the bars. A step expected to take no time has no stretch and
  can't be highlighted.
- Another sport than running has no profile: the card is the table alone, the rows have no level mark.

## As built (IOS-168)

- The zones come from TrainingKit (`PlannedIntensityClassifier.plannedTimeInZones`, TrainingKit#183), which reads each
  step's target as the classifier does when it rates the workout (the mapping behind the cards and the profile): a
  zone, a bpm range by its middle, a pace by the nearest zone of the pace model, an RPE by its scale. Unlike the
  rating, a warm-up or cool-down isn't capped at zone 2. A power target can't be read yet (no power model), so a power
  step counts as "No target", with the steps without one.
- `PlannedZonesCard`, after the Elevation card: every zone in its colour, a bar as long as its share against the
  largest, the time and the share; "No Target" last in grey. Times are grey when forecast, and for a zone without time.
  The footer says the zones are today's, and when distance or open steps are forecast.
- Left out when no step has a target.

## As built (IOS-134)

Asked for on the activity screen, not on the planned workout screen: it is the done activity's planned workout card that
shows it (corrected 2026-12-21; the first version put it here by mistake).

- **Matched Workouts**, last in the planned workout card of a done activity, under the Steps table (or in the plan section
  when the card has no steps to show): for a workout made from a template, one graph of the grade-adjusted pace of each
  earlier time it was done with similar settings, a point on the day. Under the title one line says what a match is
  ("Same type of workout and settings, whatever the route."). The matching is the kit's `TemplateProgression`
  (TrainingKit#215): the same template and every parameter within 20 % of the larger of the two values, so 32 to 50
  minutes match a 40-minute workout, either way round, and 60 does not. The figures cover the whole run, so a hilly run
  compares with a flat one; the grade-adjusted pace uses the cost curve of the run's own day.
- The graph is small (about 70 pt of plot, over a date axis) with its title ("Grade-Adjusted Pace (/km)") above it in small
  grey type, no value axis and no explanation under it, in the grade-adjusted pace colour (cyan). Only the slowest run, the
  fastest and the one shown have their pace beside them, on the left unless the point is in the first fifth of the graph's
  width, then on the right; labels are kept inside the graph. A moving average runs through the points, fainter: the mean of
  each run and its neighbours on both sides (three runs, five from ten runs on), the first and last runs keeping their own
  value, and the points themselves with fewer than three runs. Faster is higher. The activity
  being shown has a larger point inside a gradient halo.
- Power is not graphed here (asked for 2026-12-21); the kit still has each run's average power.
- A workout made from a template but with no graph shows one grey line saying how many earlier runs were found and that
  only runs done as a plan count, so a missing graph can be told from a missing run. A graph needs two runs with altitude.
- `TemplateProgressCharts` holds the points, the curve, the labels and the VoiceOver summary; `TemplateProgressLoader`
  reads the runs (all plans, whatever the loaded window), reached through `MicroCycleViewModel.templateProgress(for:)`
  from the activity's linked plan, also when that plan lies outside the loaded weeks. Not compared: the steps one by one,
  or pace at the same heart rate.

## As built (IOS-169)

- `ForecastPlace.place(for:…)` decides where: the plan's course (a race's on its day), or else the start of the last
  outdoor activity with a route or the last planned workout with a course, whichever was later. None for a workout set
  indoors, a day before today or ten days or more ahead. It reads the activities and plans the model has loaded.
- `WeatherKitForecaster` asks WeatherKit for the day, with the place rounded to 0.01° (about 1 km). The day's high and
  low; the condition, humidity and wind of its daytime part (7 to 19), when most runs are. `PlannedForecasts` keeps a
  plan's forecast for an hour for the same place and day; a failure isn't kept, and shows nothing.
- Under the title, the weather line's forecast form, on one line (asked for 2026-12-13), in smaller type where it
  doesn't fit: the condition with "9° / 3°" (high / low), the humidity, and the wind in Beaufort ("4 Bft", asked for
  2026-12-13) with an arrow the way it blows; "Forecast" under it. VoiceOver reads the force's name and the compass
  point it comes from.
- The "Apple Weather" mark and a "Data Sources" link last on the screen, which Apple asks for with its forecasts.
- The WeatherKit entitlement is on the iPhone and Mac apps; the capability must be on the app's identifier in the
  developer portal. Only the iPhone shows forecasts so far.

## As built (IOS-173)

Asked for 2026-12-13, after seeing the view on the phone.

- The intensity profile (the Steps card, its detail and the week's cards, planned and done) is drawn in the five
  heart-rate zones' own colours, blue to red as everywhere else, instead of three levels: a zone-1 warm-up is blue,
  zone 2 green, zone 4 orange, zone 5 red. Each step's zone is its target's as `plannedTimeInZones` reads it, so an RPE
  or a pace has the zone of its effort; a step without a readable target has the zone assumed for its role (zone 3
  for work, zone 1 otherwise). A done run's bars are in the zone of their average heart rate.
- The Steps card groups a repeated block: a "Repeats × 9" header, the block's steps indented under it once each.
- Expected time in zones lets heart rate pass through the zones in between from one step to the next
  (`PlannedZoneRows.passage`): half a zone's passage still in the zone before, a whole one in each zone between,
  about 20 s a zone going up and 40 s coming down, at most three quarters of the step. A step without a target breaks
  the chain. The footer says so.

## As built (IOS-176)

Asked for 2026-12-13: the passages of IOS-173 alone don't match how the athlete runs (a recovery run spends time in
zone 2, the heart rate sometimes goes higher). Decided 2026-12-13: both of the history's sources.

- The zones come from TrainingKit's `PlannedIntensityClassifier.expectedTimeInZones` (TrainingKit#184), with the
  pace history and the plan's day as cutoff, as the duration forecast. Each step's split starts from the plan with the
  passages between zones, blended with the zone mix of the similar runs the duration forecast matches; then with where
  earlier steps of the same kind and zone actually spent their time, and of those the ones after the same zone. The
  more evidence, the more it counts. The passage model moved from the app (`PlannedZoneRows.passage`) to TrainingKit.
- The footer says the basis: "From your heart rate in 13 similar runs and the steps." or, without history, "From the
  steps, with the time your heart rate takes to rise and fall between them".

## Notes (KIT-37)

A planned workout can carry free-text instructions for its day. The screen shows them in a "Notes" section under the
title and the Watch banner, above the Expected grid, and only when there are any. They are written in the add and edit
form (and so in the Mac's info panel, which saves them when the field loses focus), and sent to the watch app's Today
list. They belong to the planned day, not to the library workout, and a copy of the planned workout keeps them.

## Tickets

| Ticket | Part | What |
| --- | --- | --- |
| IOS-166 | App | The new Planned Workout screen: the course map or sport picture at the top, title, tags, the Watch banner, the Expected details grid with climb, the Elevation card in the activity's style, the ⋯ menu with Edit… and Delete |
| IOS-167 | App | The Steps card (intensity profile and step table) and its detail screen with a row per step and a highlighted step |
| IOS-168 | App | Expected time in heart-rate zones, from the steps |
| IOS-134 | App | Other times you did this template: grade-adjusted pace and power as points over time |
| IOS-169 | App | The weather forecast line: decide source and place, then fetch and show it |
