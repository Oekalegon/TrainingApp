# The iPhone redesign (IOS-100 to IOS-113)

**Status:** direction, scope and tickets agreed 2026-12-05; the tabs, the More page and the map were changed later that day.
IOS-100 (dark mode), IOS-101 (card style and workout colors), IOS-102 (the form graph's data), IOS-103 (the form
graph), IOS-104 (the form card), IOS-105 (the workout card), IOS-106 (the intensity profile) and IOS-107 (the week
screen) are built; the rest is not yet.

Mockups with made-up data (private to the author): <https://claude.ai/artifact/YQUgxaLGZM8woZSR5Gv6Sr> (Dashboard, Week,
Week scrolled, More, Map). They started from a handwritten sketch of the week screen.

## Need

On today's week screen the graph, the plan strip and the statistics fill about two thirds of the first view, the athlete's form
zone is never named, and today can be a scroll away. There is no place that shows where the athlete stands right now: the plan,
the form, what was just done, what comes next and the first race.

## Scope

- In: dark mode, a new Dashboard tab, the week screen, the form graph, the workout cards, the tabs, the More page and the
  map.
- Later: Plans, the Workout Library, the settings screens and the detail sheets. They only get dark mode now.
- Not touched: the Watch app, and the Mac app apart from the cards in its calendar, which take the same design (decided
  2026-12-05, see [`mac-app.md`](mac-app.md)). The Mac shares TrainingAppKit; anything else shared that changes must leave
  the Mac looking as it does.

## Dark mode only

The iPhone app is always dark. This is set for the iOS target only. The map stays light until it has a dark style (MVP4-101).

## Tabs

Dashboard, Week, Map, More. Plans, the library and what was the Athlete tab are reached from More.

## The More page

The athlete's picture, or initials, in a circle, with the name below it. While overlapping activities need a review, the
warning stays under the name. Then:

| Section | Items |
| --- | --- |
| Training | Plans, Workout Library |
| General | Personal Information (name, sex, age, picture, main sport, usual venue), Heart Rate Zones, Pace Zones, Calendar, Shoes, Notifications (IOS-174) |
| Integrations | Apple Health, Apple Watch, Mac |
| (none) | Map Data, Developer |

- Icons are in the primary color, without tinted tiles.
- "Library" is now called "Workout Library", on the row and as the screen's title.
- The heart-rate and pace zones move up out of Personal Information.
- Integrations replaces the Connected Services screen.
- The badge of the Athlete tab and the Watch permission banner of the week screen lead here.

As built (IOS-112, `MoreView`, `MoreRoute`):

- The Athlete tab became More (ellipsis icon). The Plans and Library tabs are gone. The overlap count is still the badge of the More tab.
- Plans and the Workout Library no longer have a navigation stack of their own; they are pushed onto More's. The Workout Library has its own search field again (IOS-114): while it is in use the results take the place of the list on the same screen, rather than lying over it (which hid the field of a pushed screen), and a template result is pushed by the library, since a link inside the results did not push while the field was in use (the cause is unknown; this is a workaround). The field appears when the list is pulled down, as on the Calendar tab.
- The Watch permission banner opens More ▸ Apple Watch ▸ Synchronisation (`MoreRoute.watchSettings`).
- Map Data holds the OpenStreetMap credit and licence (IOS-113); there is no Maps row any more.

## The map

Maps are managed from the Mac. The iPhone shows them as one map: detailed where it has the blocks, and where it lacks them the
low-resolution world map, as today (MVP4-104). The iPhone no longer lists, adds or deletes maps on its normal screens, and
the Map tab only has the button that centres on the athlete. **As built (IOS-113):** Developer ▸ Maps on This Phone keeps the list
with delete (decided 2026-12-08, so that maps added or built earlier can still be removed) and "Show a GPX Route".

## The form card

Used on the Dashboard and the week screen. From top to bottom:

1. Today's form: the zone name in the zone's color and the TSB value, with fitness and fatigue beside it.
2. The form graph.
3. On the week screen only: distance, time and load of the micro-cycle shown, each as done against planned with a bar.

As built (IOS-104, `FormCard` and `FormCardView`):

- The figures are today's while the week shown holds today; for another week they are its last day's, headed "Form on
  29 Nov", or "Expected form on 13 Dec" when that day is still to come.
- The graph's window stays around today while it holds the whole week shown; otherwise it lies the same way around
  that week's first day, reaching on to its last day if the week is longer than that.
- Distance is the main sport's, whose name heads it, since distances of different sports don't add up; time and load
  are of every sport.
- "Planned" is everything planned for the week, races included, also what is done or was missed, so a past week shows
  how much of its plan was done. A
  completed plan counts what its activity's card says it expected; without that activity loaded, it is estimated as
  before its day.
- While the week's days aren't loaded, or their load failed, the totals say "not loaded" rather than nothing done.
  The week screen loads again when a new day begins, since the graph moves with today.
- At large text sizes the card's figures and totals stack and may wrap.
- A bar fills no further than the whole plan; with nothing planned it is empty and says "none planned".

### The form graph

- The line is **fitness**, averaged over two weeks (below). Each part takes the color of the TSB zone of the averaged
  form there, changing where that zone changes.
- Behind it, transparent **zone bands follow fatigue**: since form = fitness − fatigue, a zone boundary lies at fatigue plus
  the zone's TSB limit (Risk, below −30, is where fitness < fatigue − 30). The limits come from `TSBZone` and
  `PlanGuardrails`; the app does not repeat them.
- Fatigue has no line of its own, only the bands that follow it (the dashed line of the mockup was dropped, 2026-12-05).
- TrainingKit computes `tsb(d)` from the previous day's fitness and fatigue (`FitnessMetricsCalculator`). A day's
  figures are those previous-day values, so that its form is exactly the zone shown for it: the card, the circles and
  what the line and bands average. The card's fitness and fatigue can so differ from a day's end values shown elsewhere.
- A day with an activity has a **circle** with a black border, its inside as wide as the line, filled with the color of
  the zone of that day's own form; so has a day to come with a workout or race planned, and today always (decided
  2026-12-05). A circle on a training day therefore shows how the athlete started that day, before its training.
- Today has a vertical rule and a larger circle, black inside with a wide border in its zone's color, and a small white glow
  around it, like a star. After today only the bands are fainter; the line and circles keep their colors (decided
  2026-12-05).
- The week screen highlights the micro-cycle shown. The graph shows about two months: five weeks before today and three
  after, as the mockups did (decided 2026-12-05, after a month, 15 days either side, was tried).
- The vertical axis starts at zero and reaches above the highest fitness of the year around today (half a year to
  either side), so that the line's height means the same from week to week; a window away from today takes the year
  around its week (decided 2026-12-05). The whole year counts, however few of its days are loaded, so paging back and
  forth leaves the axis where it is: the past comes from the fitness cache, without loading its activities, and the days
  ahead are computed from the plans and races (`FitnessProjection`; they used to count only as far as loaded, so the
  line dropped on paging forward and jumped up on paging back, fixed 2026-12-06). A plan further ahead than what is
  loaded, added from a sheet, counts from the next load on. Bands are clipped to the axis.
- Zone colors stay as in `TSBZone+Display.swift`: Risk red, Training orange, Recovery yellow, Race green, Detraining blue.
  Color is never the only signal: the zone is also named.
- **The line and the bands are smoothed, the figures are not** (decided 2026-12-05, replacing the daily bands: fatigue
  changes so quickly that they were jagged, while one day out of a zone matters little). Each day draws a weighted average
  of the fitness and fatigue of itself and the thirteen days before it, each day weighing three quarters of the day after
  it (the day itself is about a quarter of the average, the older week about an eighth),
  so the line's color is the zone of that average. Nothing after a day counts: planned training doesn't move the line up
  to today (this replaced a centered average, 2026-12-05).
- A day's circle stands at the day's own fitness (decided 2026-12-05, replacing a height among the smoothed bands, which
  moved with the averaging). Its color is the zone of the day's own form, so it can lie on a band of another color.
- The card's zone, form, fitness and fatigue, and what VoiceOver says, are the day's own. The line near today can show
  another zone than the card; today's circle always shows the card's.

The data behind the graph (IOS-102, `FormGraph` and `FormZoneLimits` in TrainingAppKit):

- `TrainingCore` keeps most zone limits to itself, so the app searches for them with `TSBZone(tsb:guardrails:)` instead of
  writing them down. The older Form charts, also the Mac's, take their bands from the same limits. The guardrails are the defaults, as athletes have none of their own yet.
- The window is 35 days before today and 21 after, counted in days, not calendar weeks.
- A day has no figures when the day before it isn't in the metrics, or when nothing was trained or planned up to it (fitness
  and fatigue both exactly zero). The first weeks of a short history are shown, although TrainingKit calls them warming up.
- Past and future both hold today, so that the line has no gap there.
- The range runs from zero to the highest fitness of the year, or of the line or a circle where higher, with 15% of
  that and at least 10 load points above it.
- The average takes the days of its two weeks that have figures, so at the start of a history it holds fewer. The graph needs
  the metrics from fourteen days before its window (`FormGraph.metricsRange`).
- The graph is made from the metrics the app holds, so it follows every change to them. The week screen's own load
  includes the cards of the week shown and its neighbors (IOS-104), so the graph doesn't fill in after a swipe. A graph
  elsewhere says when its window isn't covered (`coversWindow`) and can load it (`loadFormGraph`).

The graph itself (IOS-103, `FormGraphView`), after the mockup:

- 170 points high, without a vertical axis or zone names: the card names the zone. A dashed vertical line stands where
  each calendar week begins, half a day before its first day, with that day's date below it; "Today" stands under its
  rule. Dates keep apart, so about every other week is dated; a date gives way when today is close to it, also near an
  end of the graph, where labels are kept inside it, and above the XL text size all do (without today in the window,
  every other one stays). These labels stop growing at the first accessibility size.
- The line changes color where form crosses a limit between two days, not at the next day, so it changes where it enters
  the next band.
- Band limits keep their true place beyond the vertical range and the plot clips them; clipping them day by day could put
  the line in a neighboring band.
- Risk and Detraining, which have no end, fade to transparent: Risk downwards, Detraining upwards. The fade is the plot's
  rather than each area's, so past and future fade alike; it starts where the zone's limit reaches farthest into the
  plot, 1.7 times as strong as the other bands.
- Bands are at 14% opacity up to today and 6% after it; the line is the same on both sides of today. With Increase
  Contrast on, the bands are stronger and the days' circles larger.
- A window away from today that reaches into another year writes the years under the graph; VoiceOver says the year
  of every date that isn't in this one.
- The micro-cycle shown is a faint shading without a border, from half a day before its first day to half a day after
  its last.
- A missing day breaks the line and the bands; a day on its own is only its circle. A window without a single day of
  figures, also one not loaded yet, has no graph, and the card then leaves out the zone, form, fitness and fatigue too:
  only the micro-cycle's totals are left (decided 2026-12-06, instead of dashes and an empty graph saying "No Form
  Data").
- VoiceOver hears the graph's days, today's fitness and zone, and those of the last day with figures, so past and future
  don't rest on colour, and the zones of the three circles nearest before and after today. "No figures" is only said
  once the window is covered.

## Workout cards

One card for activities and planned workouts: the sport icon in a circle that also shows the intensity (filled when done,
open with the icon in the same color when planned), name, duration in yellow, distance in blue (when there is one) and
a significant climb (over 50 m) in dark green next to it, and last the load, all in the same size; a done workout's
planned values stand under the actual ones. A done workout shows its time of day on the right of the name. The day is not on the
card: the day's name heads the cards as a section header (decided 2026-12-05, instead of the mockup's day bottom right).

A planned workout has a solid outline (decided 2026-12-05, instead of the mockup's dashed one) and a fainter profile,
and no "Planned" label (decided 2026-12-05). Its estimates are written like any other value, without a "~" (decided
2026-12-05).

As built (IOS-105, `WorkoutCard` and `WorkoutCardModel`):

- One view draws a done, a planned and a missed workout on the iPhone's week screen. The Mac calendar keeps its own
  smaller cards, which share the badge, surfaces and figures.
- Only a done workout has something at the trailing end of the name, its time of day; at accessibility text sizes it
  goes under the name.
- The name may take more than one line; the figures stand under it.
- Planned and missed workouts have no label: their outlines, badges and figures set them apart, and VoiceOver says
  "Planned" or "Missed".
- VoiceOver hears each card as one button: the name, the time of day or whether it is planned or missed, and what the
  figures are. It also hears the sport when the name doesn't say it, the intensity (not of a missed workout), a done
  workout's overlap warning and a planned one's Apple Watch status.

Runs show an **intensity profile** as the card's background, since there isn't room for a separate one (decided
2026-12-05): bars along the bottom edge over the full width, width as time, height and color as intensity (the heart-rate
zone, in the zone's colour from blue to red; low green, moderate yellow and high red until IOS-173). A planned workout's comes from its steps, an activity's from its heart-rate zones. Without
that data, and for strength, the card has no profile. (This is our reading of the colored pattern in the sketch.)

As built (IOS-106, `IntensityProfile` and `IntensityProfileView`):

- The tallest bar (zone 5) is 60% of the card's height; zones 4 to 1 are 80%, 60%, 45% and 30% of that (IOS-173). A solid strip
  along the bottom edge shows the colours in full; above it the bars are mixed half towards grey, at 15% opacity for
  done runs and 9% for planned ones, to leave the figures their contrast (decided 2026-12-06). Increase Contrast
  changes nothing in the profile. With Differentiate Without Color on, the strip is 3 to 10 pt high from zone 1 to
  zone 5 instead of 5 pt for all.
- Each bar is in one of the five zones (IOS-173; until then zones 1 and 2 were low, 3 moderate, 4 and 5 high).
- A planned run's steps are as wide as they are expected to take at the pace model's paces, repetitions written out;
  where the card's duration is forecast from the pace history, a distance or open step's width can differ from it. Targets are read as for the
  expected time in zones (a heart-rate zone or range, a pace, an RPE), so a warm-up or cool-down with a hard target
  shows as hard; a step without a target is in zone 3 if it is work and zone 1 otherwise.
- A done run's time is cut into 60 equal stretches, each in the zone of its average heart rate under the zones in
  force when it started (below zone 1 counts as zone 1); a pause leaves a gap.
- Only runs have a profile. A missed workout has none, as it shows no intensity.
- VoiceOver hears the spread, e.g. "Intensity profile: 70% zone 1, 30% zone 4".

## The week screen

- Top: previous and next buttons, and "+" to add a workout or a race.
- Title: "Week 49" (the calendar week) for 7-day micro-cycles, "Micro N" for 10 and 14 days; then the dates, then
  "phase › meso". When scrolling, only the title stays, small, between the buttons.
- The form card.
- "Workouts": activities and planned workouts of the micro-cycle in order of date, under a section header per day
  (decided 2026-12-05). The days' load, fitness, fatigue and form pills go, and with them empty days.
- Time in zone and the values per day move behind a tap on the form graph (IOS-108). The daily-load and form charts
  go (decided 2026-12-06).
- Search stays.

As built (IOS-107, `MicroCycleView`):

- The title is the native large title; the dates and the plan line are the top of the page and scroll away.
- The plan line adds the load role, e.g. "Base phase › Meso 2 · Recovery" (decided 2026-12-06), leaving
  out missing levels and a role that repeats the phase. The plan's name isn't in it, also not in front of the meso's
  name (changed 2026-12-06). The micro's length and the disabled "Edit Plan" button went.
- The statistics bar is gone; the form card's totals replace it (decided 2026-12-06). Its change against the previous
  week and its LIT share are no longer shown. VoiceOver says "estimated" before a total that includes an estimate, as
  it did on the bar.
- The "⋯" menu (Today, Select Date, Export and Import Calendar) stays, next to "+" (decided 2026-12-06). "+" replaces
  the add button of each day: it opens the add sheet on today, or on the first day of a week still to come. Adding an
  activity by hand doesn't exist, so "+" adds a planned workout or a race.
- Search stays where it was, under the title.
- Races stand under their day, above its workouts. A day with only a race has a header.
- A week with nothing in it says "No workouts".

As built (IOS-108, `FormDetailsSheet`):

- A tap on the form and the graph of the form card, on the week screen and on the Dashboard, opens a sheet, which leaves
  the week's swipe and the Dashboard as they are. VoiceOver hears the hint
  "Shows time in zone and the values per day".
- A segmented control switches between "Time in Zone" (`HeartRateZoneDetailView`, loaded when the sheet opens) and
  "Values" (`MetricDetailView`, with a second control for load, fitness, fatigue or form; the chosen chart period is kept
  while the sheet is open).
- Both show the micro-cycle of the card. The totals below the graph are not tappable.

## The Dashboard

As built (IOS-109, `DashboardView`; IOS-110 for the first two cards): the first tab, and the one the app opens on. It shows the next workout, the current plan, the form card, the latest activities and the first race, in that order.

1. The next planned workout within the next seven days (moved to the top, 2026-12-06); a line says so when there is none.
2. The current plan: name, phase › meso, week x of y with a progress bar.
3. The form card, without the micro-cycle totals.
4. The three latest activities.
5. The first race: the next upcoming race of any priority, with date, priority, distance and days to go.

As built (IOS-111, `DashboardContent`, `DashboardRaceCardView`):

- The next workout is the earliest planned workout within seven days (today and the six after it) that no activity has completed;
  of several on one day the earliest by time, then by id. It is the week screen's planned card and opens the same sheet.
- The latest activities are the three that started last, newest first, as the week screen's done cards, opening the same detail
  sheet. They are looked up a month at a time back from today until there are three, up to a year back; only the three are fetched whole.
- The first race is the next race of any priority, from today (the more important one of two on a day), looked for up to three
  years ahead: its name, weekday and date, distance, priority letter and days to go ("Today", "Tomorrow", "In 36 days"). Not tappable.
- Each has its heading. Empty states: "Nothing planned in the next 7 days.", "No activities yet.", "No race planned." They are only shown
  once the stores have been read; a failed read leaves what the cards showed, or says "The workouts and the race couldn't be loaded."
  when there was nothing yet.
- The cards read their content from the model, which holds one range of days. The Dashboard widens it only when it lacks something
  the cards need (an activity, the next workout, the form graph's days); that is rare, since they lie around today. The lists are read
  again each time the tab is shown, when a sheet closes (an activity deleted, a plan edited), when workouts are imported and when a
  new day begins.

As built (IOS-116, `BottomBannerInset`): the week screen's banner (connect Health, allow distance or routes, the Watch's permission,
iCloud) also shows at the bottom of the Dashboard. It was on the week screen only, from before the Dashboard was the first tab, so the
routes banner of MAC-108 went unseen. Both read `MicroCycleViewModel.bottomBanner`, so one answered or dismissed on either tab is gone
from both. Without plans the week screen shows its empty state, with its own "Connect Health Data" button, instead of the Health banner; the Dashboard has no such state, so it shows the banner then too (`MicroCycleViewModel.bottomBanner(showsCalendar:)`). The Watch permission banner opens More ▸ Apple Watch ▸ Synchronisation from either. The banner's text stops growing at `xxxLarge` (`PermissionBanner`): it sits over the screen and doesn't scroll, and at the accessibility sizes it covered nearly all of it.

As built (IOS-110, `CurrentPlanCardView`, `CurrentPlan`, `FormCardView(showsTotals: false)`):

- The plan is the macro-cycle holding today, read from the cycle store (the model only holds the cycles around the week shown). The card
  gives its name, the plan line of today's micro-cycle (phase › meso, as on the week screen) and "Week 3 of 12". The bar is the share of the
  plan's days gone by, today included. "Week" is "Micro-Cycle" when the plan's micro-cycles aren't all 7 days.
- Before the active plan starts, the card shows the next one to start: its name, when it does ("Starts tomorrow", then in days up to two
  weeks, weeks up to ten, months after that), the plan line of its first micro-cycle and its length ("19 Micro-Cycles"), without a bar.
  The name on the card is the training plan's, or the macro-cycle's for cycles that belong to no plan.
- Without a plan holding today or ahead the card says "No current plan" and where to make one (More ▸ Plans). While it loads it shows its title
  over an empty bar; when reading the plan fails it says so, unless a plan was already showing, which stays. The cards follow a new day.
- The form card is the week screen's, without the totals: today's form, fitness and fatigue, and the graph around today. Without form data
  (nothing to load yet) it says "No form yet".

## Not designed yet

To settle in the tickets that need them:

