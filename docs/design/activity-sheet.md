# The activity sheet redesign (IOS-117 to IOS-137)

**Status:** direction, scope and tickets agreed 2026-12-09. Built: IOS-117 to IOS-119, IOS-122 to IOS-126, IOS-133 (grade-adjusted pace)
and IOS-137 (the weather line). This replaces MVP4-100 (a full activity
sheet designed as one piece); what it asked for is taken up below. The map at the top is already built (MVP4-109).

It started from a handwritten sketch that compares the activity screens of Strava, Apple Fitness and this app, and draws a
new design. The questions it left open were answered one by one on 2026-12-09; the answers are below.

## Need

Today's activity sheet (`ActivityDetailSheet`, now `ActivityDetailScreen`, and `ActivityDetailView`) is one long grouped Form: overlap, plan link, a sport
picker, heart rate over time, the workout steps, load, heart-rate zones and a red Delete button. The sport can be changed in
the middle of what should be a read-only view, the background is dark grey, the planned workout is far down, and the graphs
have no histograms or splits.

## Scope

The work is split in two projects (decided 2026-12-09):

1. **The new sheet with the data stored today.** An `Activity` holds heart rate (`heartRate`) and speed (`speed`) over time.
   Elevation and cadence were first only totals and averages (`ElevationStats`, `CadenceStats`; their series came with IOS-127); power, vertical oscillation and
   ground contact time aren't stored. Everything that needs only heart rate, speed and the steps is built first.
2. **The data that's missing.** Elevation, cadence, power and running dynamics over time are stored in TrainingKit and
   imported from HealthKit and Strava (see also FIT-4). Their cards appear as each lands.

- Later, each its own ticket: "other times you did this template", the Mac, and similar runs and
  segments.
- Not touched: the Watch app. The Mac keeps its current activity view until it adopts the shared views (IOS-135).
- The views are built in TrainingAppKit so the Mac can use them later.

## Presentation

- **Changed 2026-12-09 (IOS-117):** the activity is not a sheet. It is pushed onto the tab's navigation stack (Dashboard,
  Week, More, and the search results), with the back button to return and the tab bar still showing. Its detail screens
  are pushed onto the same stack. The planned-workout detail is pushed the same way.
- The background is pure black, and the cards are dark grey. Pushed screens get this from the system: the dark grouped
  background is black at the base interface level. Sheets that remain (adding a workout, editing, pickers) stay as iOS
  draws them, dark grey. The app stays dark only (IOS-100).

As built (IOS-117): `ActivityDetailScreen` and `PlannedWorkoutDetailScreen` (renamed from `…Sheet`) have no navigation
stack or close button of their own; Dashboard, Week, More and search push them with `navigationDestination(item:)`.
Deleting pops the screen. Dashboard and search reload when the athlete comes back, as they did when the sheet closed.
The Mac is unchanged: it has its own views. An earlier attempt made every sheet black (a base interface level override);
it was dropped in favour of pushing.

## Layout

The main sheet is a column of compact cards. Each card has a small chart and two or three figures; tapping it pushes its
detail screen. The cards on the main sheet don't react to dragging.

From top to bottom:

1. **The map**, or a header for activities without a route.
2. **The title**, sport and place, with the **tags** as chips under it.
3. **The weather line.**
4. **The overlap banner**, only while the activity overlaps another.
5. **The details grid.**
6. **The planned workout**, only when the activity is linked to one, or a card suggesting a link (see below).
7. **Elevation** (project 2).
8. **Heart rate.**
9. **Pace** (speed for cycling).
10. **Power** (project 2).
11. **Running dynamics** (project 2).

A card without data is left out.

### The top

- **With a route:** the map, fading into the black below it, with the close button and the ⋯ menu over it. This is
  `ActivityHeader` (MVP4-109, `ActivityRouteHeader` until IOS-118), which already shows a still map with the activity's name over its faded lower part and
  opens full screen on a tap; the redesign builds on it.
- **No labels on the pictures (IOS-149).** The still map in the header, the small map of the edit sheet and the one on the
  elevation screen are pictures, so they write no names of places, roads or water. Only the map that is panned and
  zoomed (the header's full-screen map, the Map tab) has labels (`RouteMapView`'s `showsLabels`).
- **The map type (IOS-149).** The edit sheet has a **Map Type** row under its map, when the
  activity has one. It opens its own sheet (`MapTypeSheet`): the route drawn small in each look (Standard, Dark, Winter), side by
  side, the chosen one with an orange border and a check mark, and an **Automatic** switch below. It is **per activity**: it changes the maps of that activity (its header, the edit sheet, the elevation screen
  and the full-screen map) and no other, and is saved on this device (`ActivityMapTypes`, in the defaults, keyed by the activity;
  not synced, since it is how the athlete likes to see one activity and not health data). **Automatic** is the default: dark when the
  sun had set where the activity took place when it started (`Daylight.isNight`, between sunset and sunrise by the sun's height at
  the route's middle; by the clock, 19:00 to 7:00, without a route) and standard otherwise. The Map tab and the map previews are
  not of an activity: they are automatic, by the clock. The GPX route screen and the Mac's workout preview have no activity either, and draw the standard map. The saved choice
  is forgotten when the activity is deleted.
- **The orange (IOS-149).** The app's accent colour is orange (`AccentColor`, `AppAccent.hex`) and so is the line of a route on a map
  and in the sketch, with the green start and red end kept. The line is 4 points wide with a thin solid edge: white on the light
  maps and near-black on the dark map, so that it is not a bright ring there (`AppAccent.routeStyle(onDark:)`).
- **No park borders on the pictures (IOS-149).** The pictures also leave out the borders of national parks, nature reserves and
  other protected areas, which look like paths without a name; national and state borders stay. The zoomable map keeps all.
- **The map never downloads or asks to download when the sheet opens.** If the map blocks for the route aren't on the
  phone, the route line is drawn on a plain dark background. A download can only be offered from the map's own full screen.
- **Without a route** (treadmill, pool swim, strength, indoor ride, calendar import): a shorter header in the sport's
  workout color (IOS-101) with the sport's icon.

As built (IOS-118): the sport's header takes the activity's intensity colour, as its card's badge does (IOS-101), since
workouts are coloured by intensity, not by sport. Above the name is the place, with a compass; under it the sport and venue, a
step smaller than the name, not bold, close under it and in the intensity colour, and the date.
The place is the town at the route's start from Apple's reverse geocoder (decided 2026-12-09), looked up once and kept;
an activity without a route names none. Where the blocks are missing, the line is drawn on the background projected as
the maps are, and a tap opens the full-screen map, which explains.

### The weather line

- Under the title (decided 2026-12-09, from the sketch): the condition's icon with the temperature, and the humidity.
- HealthKit puts the weather in a workout's metadata (`HKMetadataKeyWeatherTemperature`, `…Humidity`, `…Condition`);
  nothing imports it today (IOS-137). Wind isn't among them: it is shown only if a source for it is found.
- Left out when there is no weather, as for most indoor workouts.
- Only for outdoor activities (decided 2026-12-10): not for an indoor venue; without a venue, running, cycling, walking
  and hiking count as outdoors and the rest, such as strength training, as indoors.
- As built (IOS-137), as two figures side by side under the date, over the header's picture, each with its symbol on the
  value's line and a small label under the value: the temperature in the phone's unit ("Weather") and the humidity
  ("Humidity", a blue symbol). The weather symbol is a sun, moon, cloud, rain and so on in its own colours, from the
  recorded condition and whether it was dark at the start (the sun's height where the route is; 19:00 to 7:00 without
  one). Without a recorded condition it is a sun or a moon: nothing says whether it was cloudy.
  TrainingKit keeps the weather on `Activity.weather` and reads it after launch for workouts imported before. Wind isn't
  shown.

### The details grid

- There is no separate row of headline figures (decided 2026-12-09). The grid holds all the figures.
- Time, distance, load and average heart rate come first. Load is among them because it feeds the form graph, and it isn't
  always from heart rate (an estimate, or from how hard it felt). An estimated load is marked as such.
- Then the rest, depending on the sport: pace or speed (pace per 100 m for swimming), climb, calories and
  so on.
- As built (IOS-118), under "Activity Details", with what belongs together side by side (decided 2026-12-09): time,
  distance and pace (per 500 m for rowing) or speed; load, average and maximum heart rate; then climb,
  the elapsed time when it is a minute longer than the moving time, and how hard it felt. Calories aren't stored, so they wait for an
  import. The old sections stay below the grid until their cards and the ⋯ menu replace them (decided 2026-12-09).

### The ⋯ menu

- **Edit…** opens a screen to change:
  - the sport (no longer changed on the sheet itself),
  - the title,
  - the tags,
  - how hard it felt (`perceivedExertion`),
  - notes (a new field on `Activity`).
- **Link to Planned Workout…** (or unlink).
- **Delete**, which replaces the red button at the bottom.

As built (IOS-119): Edit has the title (the plan's or sport's name shows in the empty field), sport, venue, relative
effort and notes, and since IOS-120 the tags. The venue is a row of on/off buttons (road, trail, track, treadmill), with a
second row for a track (indoor, outdoor) or a trail (on-trail, off-trail). Relative effort is a slider of ten steps
(Easy, Moderate, Max Effort); the details grid shows it after the maximum heart rate as Easy (1–3), Moderate (4–6) or
Hard (7–10) with the number. Saving keeps the screen open and updates it. The athlete's title is also
what lists and search show. Notes have their own section under the details grid. An unlinked activity shows the suggestion card (IOS-121)
or nothing there.

### Tags

- A few built-in tags (race, long run, workout, recovery) and tags of the athlete's own.
- Shown as chips under the title; activity lists can be filtered on them, and "other times you did this template"
  (IOS-134) can use them.
- A linked planned workout sets a tag by itself: Workout, except that a long run gets Long Run (and a race Race, a
  recovery Recovery). The athlete can change or remove it.

As built (IOS-120): the athlete's choice is stored on the activity (`Activity.tags` in TrainingKit). While they haven't
chosen, the activity shows the tag of its linked planned workout (long run, race and recovery from the session type,
Workout for every other), so linking and unlinking need no writes; an empty choice means they removed them
all. Edit has a Tags section with a pill per built-in and own tag, filled when on, and a field for a new one. The chips are under
the date. Search (Calendar tab) has a row of the tags in use to filter activities on, and typing a tag's name finds
them too. A race entered as a race, with no linked planned workout, sets no tag.

### Overlap and the plan link

- Overlap (duplicate, merge, conflict, join, possible multisport) needs the athlete's action, so it is a yellow card
  under the title, "Overlap" in a larger font, not a menu item. It disappears once resolved, or when its Dismiss button dismisses
  it for good: card badges, the More count and the review list leave it out too. Dismissals are stored with the
  activities, on the device. Other pairs of the same activity still show.
- After a join the screen stays and shows the joined activity, with a card after the planned workout card that lists its
  parts. Undo Join is in the Edit sheet, and the card says so.
- Linking to a planned workout is in the ⋯ menu. An activity without a plan gets a card in the planned workout's place
  when an unmatched plan of that day has its sport: the one whose duration and distance are closest, with a button that
  links it.

## Moving through the charts

Within one detail screen the charts move together: dragging along one shows the same moment on the others, and moves a
marker on the map where the screen shows one. So each detail screen keeps one shared moment that its charts and map read. The
cards on the main sheet don't take part, and screens don't share a moment.

## Elevation

As built (IOS-130), above heart rate, left out without elevation samples (so also indoors):

- **The card:** altitude over time in brown, with max, median and min elevation, ascent and descent, and a table of
  the climbs under the chart (a small profile in the zone colours, sloped by average grade; distance, ascent, grade and the pace or speed over
  it, without pauses). The details grid has Ascent and Median Elevation, in the same brown.
- **Grade zones** colour the fill under the line, warm going up and cool going down, with bounds of their own since a
  climb tires the heart and lungs and a descent the legs: climbs at 3, 6, 10 and 15 % (moderate, steep, very steep,
  extreme), descents at 5, 10, 15 and 20 %. Gentle ground between them isn't coloured. A climb's grade in the table has
  its zone's colour, and the detail screen has the distance and time in each zone (`ActivityGradeZone`). Surface and
  technicality can't be read from altitude and aren't shown.
- **The detail screen:** the chart large, the route on a map with a marker that follows the finger (no marker in a pause
  or where the route says nothing), min, median and max, the same climbs, and the Watch's own ascent and descent, labelled
  as the Watch's: its barometer can be off when clothing covers it. The route's figures are the main ones.
- **The marker** is a view over the map, not a map overlay, so moving it doesn't draw the map again. The elevation
  samples carry only a time, which is looked up in the route (the pieces' routes for a joined activity).
- **Grade** for the zones is taken over 50 m of horizontal distance, from the speed samples' distance, never across
  a pause.
- **A climb** is at least 200 m long, gains at least 10 m and averages at least 3 %. A dip of up to 5 m is part of it;
  the flat before and after (under 2 %) is left out, and a long flat step makes two climbs. A stop doesn't cut a climb,
  a jump in altitude over a pause does.
- **A descent** is the same turned over, but averages at least 5 %, where the moderate descent zone begins.
- **The table** lists the climbs and then the descents, each under a header of its own and hardest first, by height ×
  average grade: the two are hard in different ways, so they aren't ranked against each other. All first choices
  (`ActivityClimb`).

**Rows highlight their stretch:** a tap on a climb, a split or a planned step in the table under a chart marks where
it was on that chart and dims the other rows, as a tap on a best effort does on the pace chart; a second tap clears it.
The rest of the card still opens its detail screen.

## Running dynamics

As built (IOS-132, decided 2026-12-11), the last card on the screen, below the splits, with a section for each metric
the run has readings of (left out otherwise; the card itself without any):

| Metric | Unit (inches and feet for miles) | Source |
|---|---|---|
| Cadence | steps a minute | the step count's cadence samples |
| Ground contact time | ms | the Watch's running dynamics |
| Vertical oscillation | cm (in) | the Watch's running dynamics |
| Step length | m (ft) | the Watch's stride length, which HealthKit measures per step, so it matches the cadence without a conversion; called "step length" everywhere |
| Vertical ratio | % | derived: each oscillation over the step length at the same moment |

- **Figures:** the median as the headline and the 10th to 90th percentile beside it. There is **no maximum** for any of
  them: a maximum is a sensor spike, a sprint or a descent. A third column, right-aligned, rates the median: Excellent, Good, Fair, or
  Low (cadence) / High (contact time, oscillation, vertical ratio) at the poor end; Excellent and Good in the metric's
  green, Fair in a faded orange, Low and High in a faded red. The bands are the colour gauges of Garmin's running
  dynamics (its owner's manuals; the chest-strap ranges for oscillation and ratio): cadence 185 / 174 / 163 spm;
  contact time 218 / 249 / 278 ms; oscillation 6.4 / 8.2 / 9.8 cm; vertical ratio 6.1 / 7.5 / 8.7 %. They are for a typical
  runner, and the Watch is not a chest strap. Step length has no rating: it depends on height. The bands ignore pace (IOS-152).
- **Which moments count:** walking, stops and very slow running are left out of the figures (in a run a moment counts
  when the cadence is 130 or more, or else the speed 1.5 m/s or more, so a steep slow climb at a running cadence counts;
  without cadence the speed decides; a walk or a hike is not judged by its pace). Readings count
  for how long they lasted, not one each (`ActivityRunningMetric.percentile`). The line still shows every reading.
- **The chart** of each metric: the line in its colour with a gradient, the range as a band and the median dashed, with a
  line where each recorded step began. The y axis is hidden on the card, as on the elevation card, and shown on the detail screen.
- **By pace (IOS-152):** on the detail screen, under the chart of ground contact time, vertical oscillation and step length, a table of the
  median within each band of pace, fastest first: bands 30 s/km wide (45 s/mi), a minute of readings at least, only
  the running moments, and nothing when fewer than two bands qualify. Each band has its own rating, from the same
  ranges as the headline, so a slow band can rate worse than the run did. Cadence and the vertical ratio have no table.
- **By grade (IOS-152):** on the detail screen below it, the same median within each grade zone of IOS-130 (the steepest climb first), a
  minute of readings at least, and only with two zones or more: on a climb the contact time is longer and the step
  shorter, so the flat is the fair comparison. The zone bounds are IOS-130's until IOS-153 decides them.
- **Speed check (IOS-152):** a speed is the cadence times the step length, so when the median of that over the measured
  speed lies outside 0.8–1.2 a line under the cadence chart says so: about half means the cadence may be strides, about
  twice that the step length may be a stride. Nothing when it fits or without a minute of all three readings.
- **Which activities:** cadence for running, walking and hiking, and for a ride the pedals' revolutions a minute (rpm) as
  its only metric, with no rating and under the title "Cadence" (IOS-152); the details grid has no cadence or running dynamics, they live on this card; the other four where the Watch recorded them (runs only,
  Series 6 and later).
- **The detail screen (IOS-132):** a tap on the card (its header has a chevron) pushes `ActivityRunningDynamicsDetailScreen`: a section for each metric with the figures large, the chart taller with a value axis, the speed check line, and the pace and grade tables, which the card does not have. The charts do not yet move together under a finger.
- **Of Height (IOS-154):** the step length card's third column is the median step as a share of the athlete's height
  ("61 %"), where the other metrics show a rating, and only when a height is set (Personal Information). Step length
  has no rating: what suits a runner depends on height and pace, and there is no source of ranges yet.
- **Later** (not built): a rating for step length; left and right ground contact balance where a source has it (Apple
  Health doesn't); running power.

### Figures and units

A figure's unit is written small after its value, as the heart rate card does: "136 bpm" is a large 136 and a small bpm. This holds
for the details grid, the cards' figures, the planned workout card's planned, done and difference, and the table cells that
have a unit (pace in the step and splits tables; distance, height and pace in the climbs table; distance in the grade
zones table; the range in the heart-rate zones table). `ActivityFigure` takes the unit as a parameter, or else splits it off
the end of the value text (`ActivityFigure.split`), which only knows the formats written today: a text with words in
it needs the parameter.

## Heart rate

- **Zones:** the ones that applied on the activity's date, not today's, so an old activity keeps its colors when the zones
  change. This needs a history of the zones, or of the heart-rate values they come from (IOS-122).
- **Colors:** the zone colors already used by the intensity profile and the workout cards (IOS-101, IOS-106).
- **The card:** heart rate over time, colored by zone, with average and maximum. Under it the histogram with the
  80th percentile above it, and a table of zones 1–5 (and below zone 1, when there is time there) with each zone's range, time and share (added 2026-12-10). The range is left out where it doesn't fit. Average, maximum
  and 80th percentile each have their zone beside them as a figure of its own, with one decimal ("2.6": how far through zone 2).
- **The detail screen:** the same chart large; the continuous histogram (`HeartRateHistogramChartView`, a line, not bars);
  and time in each zone.

## Pace

- **The card:** pace over time, with average pace.
- **The detail screen:** pace over time; splits per kilometre (or mile); and a continuous pace histogram, drawn like heart
  rate's but without zone colors.
- **Splits:** the Watch's own kilometre and mile splits (its `HKWorkoutEvent` segments, see WATCH-116) where the workout
  has them; otherwise worked out from the speed samples.
- No pace zones on these charts yet.
- Cycling shows speed. Swimming shows pace per 100 m.
- A run's pace axis stops at 10 min/km (or 1.3 times the run's median pace, for a slower runner): a walk or a stop is drawn
  at the slow edge instead of squashing the running into a thin band. Its real pace is kept for the readout (IOS-133).
- Grade-adjusted pace (IOS-133) is on hilly runs only: see "Later" below and `grade-adjusted-pace.md`.

## Power

As built (IOS-128, IOS-131, decided 2026-12-14), a card after the pace and splits, before the running dynamics, for a
run with the Watch's running power or a ride with a power meter's cycling power (both read from Health into
`Activity.powerSamples`, 5 s windows).

- **Zones (IOS-180, 2026-12-18):** with a threshold power on the profile for the sport (typed in under More ▸ Power
  Zones, one per sport and power source), the line is drawn in shades of the power pink, stronger the harder the zone
  (`ActivityPower.color(forZone:)`: from 30 % to full pink across Stryd's five running zones or Coggan's seven cycling
  zones), and a table under the histogram gives the time in each zone (`ActivityPowerZonesTable`, also on the detail
  screen). The zones are the ones in effect when the activity started. Without a threshold the line is one pink, as
  before. The histogram, like the heart rate one, has a faint band per zone behind it and each zone's shade under its
  curve, and a thin pink line up to the curve where one zone meets the next (one pink without zones). The zones are those of the activity's power source (`Activity.powerSource`, IOS-184: the Watch, Stryd or a power
  meter, read from Health); an activity whose source isn't read yet counts as the Watch's for a run and a power meter's for a ride
  (`PowerSource.assumed(for:)`, also where the threshold sheet starts).
- **The card:** average, maximum (held 10 s, so a spike isn't the maximum) and normalized power (`PowerStats` in
  TrainingKit: the 30 s rolling average, its fourth powers averaged, the fourth root), the line over time from 0 W with a
  line where each recorded step began, and the histogram under it: a continuous line like the pace one, in bins of 10 W
  for a run and 20 W for a ride, the top 1 % of the time left out so a spike doesn't stretch the axis.
- **The detail screen:** the figures, the line large with a value axis, and the histogram; dragging along the line marks
  the same power on the histogram. On the Mac it is the info panel's Power tab.
- **Watts per kilogram (IOS-188, 2026-12-19):** with a body mass from Apple Health (`AthleteProfile.bodyMassHistory`, read
  on every profile refresh, two years at a time, older readings kept) the card gets a caption under the figures ("3.4
  W/kg average · 68 kg") and the detail screen a "Watts per Kilogram" section (average, normalized, body mass). The mass
  is the latest reading on or before the activity's day, so an old run doesn't change with today's weight; a run from
  before the first reading takes the first. Without a mass none of it shows. Body mass is a Health type of its own, so
  an install that connected earlier is asked through the "Allow cadence and power" banner. VoiceOver says "watts per
  kilogram", not "W/kg".
- **Heart rate drift (IOS-188):** on a run or ride of an hour or more the detail screen has a "Heart Rate Drift" section:
  the power per heart rate of the second half against the first (the first 10 minutes left out), as a percentage with a
  sentence on what it means. It only means something on a steady effort.

## The planned workout

The card shows the planned figures against what was done, with the difference, and the two figures below. The template's
name leads to the template. The figures are one row of three per measure (duration, distance): Planned, Done and the
Difference with its share of the plan after the unit (IOS-152), in the columns and font of the other cards' metrics
(`ActivityFigureColumns`, so at the accessibility sizes they stack like those); an estimated planned value is grey.

Its detail screen has one row per step. The heart rate and pace charts stay at the top while the steps scroll under them,
and tapping a step highlights its span in the charts and fades the rest (MVP4-100 asked for this: today the highlight can
be off screen, above a long list of steps). The steps come from what the Watch records (WATCH-116).

### How well the plan was followed

Two figures (decided 2026-12-09):

- **Completed:** the share of the planned steps, and of their planned duration or distance, that was done.
- **On target:** the share of time spent inside each step's target, weighted by time, over the steps that were done.

Rules:

- A step is judged on what its target sets: heart rate, pace or power. A step without a target counts only towards
  completed.
- **Heart-rate steps:** the start of a step isn't counted until heart rate first reaches the target, at most about 30 s per
  zone of difference between this step's target and the last, and never more than 2 min. If it hasn't reached the target by
  then, the rest counts as off target. Heart rate needs time to follow; the exact numbers are to be tried on real runs.
- **Pace steps:** the first 10 s of a step aren't counted, and pace is judged on a 10 s rolling average, so GPS noise isn't
  counted as off target. Pace changes almost at once.
- A skipped or shortened step lowers completed, not on target.
- Time after the plan's last step is shown, but not scored.

## Later

- **Other times you did this template** (IOS-134): earlier activities linked to the same template with the same steps and
  each setting within ±10%. They are compared on pace (or power) at the same heart rate for each main step, which shows a
  change in fitness rather than in conditions. The card is left out when nothing matches.
- **Grade-adjusted pace** (IOS-133, built 2026-12-16; model in `grade-adjusted-pace.md`): only on hilly runs, those that
  climbed at least 10 m per km. On the pace card, after the best efforts: an "Average Grade-Adjusted Pace" figure and a GAP chart on the
  pace chart's time axis, over one range shared with the pace chart (widened at the fast end to hold the GAP line), so the two lines read against each other; the same
  chart on the pace detail screen. On the splits card: a GAP column in the table and a bar chart of each split's GAP under
  the pace bars. A bar's opacity is where its figure sits on that shared axis, for pace and GAP alike, so a faster GAP is more opaque than a slower pace. The planned workout card's interval table has no GAP column: it already has goal, time, pace and heart rate, and a fifth column would not fit at larger text sizes. A step's target is judged on the actual pace anyway, and the GAP chart on the pace card shows what the hills cost (decided 2026-12-16).
- **The Mac** (IOS-135): it adopts the shared cards and detail screens, probably in two columns (map and charts side by
  side).
- **Similar runs and segments** (IOS-136): needs routes matched against each other, a feature of its own.

## Tickets

Project 1, with the data stored today:

| Ticket | Part | What |
| --- | --- | --- |
| IOS-117 | App | The activity and planned-workout details pushed instead of sheets, on black; cards stay dark grey |
| IOS-118 | App | The new activity screen: pushed (IOS-117), the map header of MVP4-109 or a sport header, title, details grid by sport |
| IOS-119 | TrainingKit, App | The ⋯ menu and Edit screen: sport, title, how hard it felt, notes (new field); Delete moves here |
| IOS-120 | TrainingKit, App | Tags: built-in and own, set from the planned workout, chips under the title, filtering in activity lists |
| IOS-121 | App | Overlap as a banner; linking in the ⋯ menu; a card suggesting a matching planned workout |
| IOS-122 | TrainingKit | Heart-rate zones as they were on a date |
| IOS-123 | App | Heart rate card and detail screen |
| IOS-151 | TrainingKit, App | The sensors that measured the heart rate, named in small type at the bottom of its card, the one with the most readings first |
| IOS-124 | App | Pace card and detail screen: chart, splits (the Watch's where present), histogram; speed for cycling, per 100 m for swimming |
| IOS-125 | TrainingKit | Completed and on target for an activity against its planned workout, with the ramp rules |
| IOS-126 | App | The planned workout card; its detail screen with a row per step, charts that stay in view, a tapped step highlighted |
| IOS-137 | TrainingKit, App | Weather: import temperature, humidity and condition from the workout's metadata; the weather line |

Project 2, the missing data:

| Ticket | Part | What |
| --- | --- | --- |
| IOS-127 | TrainingKit, App | Elevation and cadence over time, stored and imported from HealthKit and Strava |
| IOS-128 | TrainingKit, App | Power over time, stored and imported |
| IOS-129 | TrainingKit, App | Vertical oscillation, ground contact time and stride length over time, stored and imported |
| IOS-130 | App | Elevation card and detail screen |
| IOS-131 | App | Power card and detail screen, built like heart rate's |
| IOS-132 | App | Running dynamics card and detail screen: cadence, vertical oscillation, ground contact time, stride length |

Later: IOS-134 (other times you did this template), IOS-135 (the Mac), IOS-136 (similar
runs and segments).

### Building the screen: stack

`ActivityDetailView` is close to a device's main-thread stack (about 1 MB; the simulator's is 8 MB, so it hides the problem).
A `@ViewBuilder` function's result type is written out in full inside the list's content type, and with the grade-adjusted
pace added that type got large enough that opening an activity with a planned workout overflowed the stack in the Swift
runtime's type decoding (IOS-133). The pace sections and the planned workout's step bars are therefore named views
(`ActivityPaceSections`, `ActivityStepBars`), and the list is built in three parts. Add new sections as named views, not as
functions of `ActivityDetailView`. Measured in a debug build, the pace section is built at about 80 to 140 KB of stack this
way instead of about 900 KB.
