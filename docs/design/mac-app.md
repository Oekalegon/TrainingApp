# The Mac planning app (MAC-100 to MAC-111, MVP4-106)

**Status:** proposed 2026-12-03; the choices under "Decided" were made on that day. Being built: the calendar and the direct link
work (see "Built").

## Need

A Mac app to plan training on a large screen, with all the planning data and the workout history beside it. The Mac also builds and
holds the maps for the places the athlete trains (building them on the phone was too slow, MVP4-105).

## What may go where

- App Review guideline 5.1.3(ii) says apps may not store personal health information in iCloud (read 2026-12-03, page last
  updated 2026-10-16). So completed workouts, their routes and the athlete's health values never go through iCloud. TrainingKit
  already keeps them in its local-only store (MVP2-131).
- A Mac can't read Health (`HKHealthStore.isHealthDataAvailable()` is `false` on macOS 27.2). Everything from Health comes from
  the iPhone.
- Nothing was found that forbids sending health data directly between the athlete's own devices. It needs clear disclosure in the
  app and the privacy policy, and nothing goes to third parties. The Developer Program License Agreement was not read for this.
  The guidelines also apply to the Mac App Store and TestFlight.

## Two routes

| Data | Route |
| --- | --- |
| Planned workouts, structured workouts, templates, plans, cycles, races, goals, preferences | iCloud (the synced store, as now), both ways |
| Completed workouts, with deletions and joins | Direct, iPhone to Mac |
| Athlete profile | Direct, iPhone to Mac |
| Routes of completed workouts | Direct, iPhone to Mac |
| Courses of planned workouts | Direct, Mac to iPhone |
| Map blocks | Direct, Mac to iPhone |
| Fitness, fatigue and form | Not sent: each device computes them from its own workouts |

On the Mac, everything that came over the direct route goes into the local-only store.

## Done before it is uploaded

A planned workout linked to a completed one carries that activity's id (`completedActivityID`), and the field already syncs through
iCloud (MVP2-134; for newer imports it is the Health workout's id). So the Mac knows a plan was done before the workout arrives.

- The Mac shows such a plan as **done, not yet uploaded**, with its planned steps: never as planned or missed.
- After the upload, the actual figures appear beside the plan.
- Until then the planned load is not counted as actual without saying so: a week with such a plan is marked incomplete in the
  weekly totals, and so is the load and form graph from that day on.
- Nothing is added to the synced record. Actual distance, duration, pace, heart rate, load and route stay out of iCloud. That the
  bare id may sync is our own reading of guideline 5.1.3(ii), which says nothing about it; if that changes, the link moves to the
  direct route and the done state waits for an upload.
- A workout without a plan appears on the Mac only after an upload.

## Decided

**The app**

- A native macOS target in this repository, sharing TrainingAppKit, with screens made for the Mac.
- The first version is planning with the history beside it.
- Completed workouts are view-only on the Mac at first. Changing them (and linking them to plans) stays on the iPhone.

**The calendar**

- The main view is a monthly calendar, with weekly totals and the load and form graphs above it.
- The calendar's text is in the system's normal and title sizes, not its caption sizes (2026-12-05).
- The workouts and races in the days are the cards of the [iPhone redesign](ios-redesign.md), smaller (IOS-101, asked for
  2026-12-05): a badge with the sport that also shows the intensity (filled when done, an open circle when planned, grey
  when missed), the name in bold beside it, and the duration (H:MM:SS), distance, climb (over 50 m, in meters) and training
  load. A done workout has its time of day, and its plan's expected values under its own. In a narrow day the name is cut
  short, with the time of day kept on its line, and figures that don't fit are left out: the climb first, then the distance,
  then the load. A completed workout is on a filled card, a planned one on a fainter one with a solid outline, a missed one
  has only a thin outline. The Mac follows the system's appearance, so the surfaces are tints of the text colour and the
  figure colours are darker in light mode. Planned loads are estimated as in the inspector and the graphs, with the estimate
  refined by the completed plans (a done workout's expected load only by those before it). Planned durations and distances
  are forecast without the athlete's paces, as the calendar's figures were before, so they can differ from the iPhone's.
- The workout search fields, in the library and when choosing a workout for a day, are rounded, lighter than what they
  stand on, with an x that clears them (`MacSearchField`; the app's own, since the system's field is darker than the sidebar
  in dark mode, 2026-12-05).
- One **+** menu adds things: **Plan Workout**, **New Race**, **New Goal** and **New Training Plan**. It sits in the row of
  icons atop the sidebar, next to the filter button, on the Plans side (not in the window's toolbar); the sidebar's headers
  have no buttons of their own (2026-12-05).
- Planned workouts move by drag and drop. With **Option** held the drop plans the workout again instead, and only then does the
  cursor show a "+". A plan that is done can't be moved, so dragging it always copies.
- A completed workout **that is linked to a planned workout** can be dragged to a future date. That adds a new planned workout with
  the steps of the one it was planned from. A completed workout without a plan can't be copied this way.
- If that workout has a route, the Mac asks whether to copy it too, as the new plan's course.
- Workouts and plans in the calendar are selectable. An inspector panel beside the calendar shows everything about the selected
  one (decided 2026-12-04, instead of a popover on click; there is no window per workout either).
- The workout library is a panel left of the calendar, from which a workout is dragged onto a day (decided 2026-12-04). Since
  MVP2-162 its workouts are an outline, sport ▸ kind ▸ folder ▸ workout, with kinds and folders that open and shut with a
  click and stay so; a workout dragged onto a folder is filed there, onto its kind taken out of its folder; its context menu
  has Move to Folder. The workout chooser for a day is the same outline. The step
  builder opens as a sheet over the calendar, as on the iPhone (decided 2026-12-04; see "The step builder" below).
- The inspector saves each change as it is made, with no Edit, Save or Cancel, and a dropped workout is planned at once; Delete
  is in the workout's context menu and on the Delete key; undo and redo cover all of it (decided 2026-12-04).

**Races and goals** (MAC-105, decided 2026-12-04)

- The panel left of the calendar switches between **Workouts** and **Races & Goals** (since 2026-12-05 races and goals are on
  its Plans side, see MAC-106). A race is also selectable on its calendar
  day, and dragged to today or later to move it.
- A new race or goal is stored at once and then changed in the inspector, like a dropped workout. A race starts as a 10K of
  secondary (B) priority, so it counts in the load graph straight away; a goal starts in the athlete's own words.
- A race has the iPhone's fields (name, date, distance, priority), its race-day target (pace, heart rate or effort) and an
  expected load.
- Goals are made, changed and deleted, with notes. Nothing shows progress towards them yet.

**Season and cycles** (MAC-106, decided 2026-12-04)

- A season is a training plan with its cycles; there is no record of its own.
- In the calendar a thin band in the phase's colour runs over the days of each micro-cycle of the plan in use, labelled where
  it starts, so that 10- and 14-day micro-cycles show too. A click selects the micro-cycle.
- The panel left of the calendar is a sidebar with the look of Apple Mail's, with two sides chosen by icons in a segmented
  control at its top, on the same ground and with no divider under it: **Plans** (first) and **Workouts**. A third side for
  races and goals was dropped on 2026-12-05, as the races are on the Plans side. On the Plans side a button at the end of
  that row leaves only current and coming plans and races: no past races, and no archived, cancelled or finished plans.
- The Plans side has, under larger headers, **Races**, **Goals**, **Training Plans** and the picked plan's phases under
  its name, without dividers between them (2026-12-05).
- A plan's first division is its **phases** (conditioning, base, structural, specific, …), then **meso**-cycles, then
  **micro**-cycles. A numbered micro-cycle is called a "Week" only when it has seven days, and a "Micro" otherwise.
- A micro-cycle's row and its band name its load after its name, except build, which is the usual one. A recovery micro-cycle's icon, figures and
  band in the calendar are in the secondary colour instead of its phase's; its title stays primary (2026-12-05).
- Phases, meso- and micro-cycles have their dates on a second line. Today's phase, meso-cycle and micro-cycle are highlighted, and
  each row ends with the time and distance done and planned, the time above the distance (dates and stacking 2026-12-05).
  A click on a cycle shows its first month. A plan's context menu has Activate, Rename, Duplicate, Archive and Delete. Archive asks first (APP-81), here and in the inspector.
- The inspector on a plan has its name, status, dates, target race and projected form, as on the iPhone. On a cycle: name,
  phase, load role and length, saved as they are chosen, with undo and redo.
- A changed length moves the boundary with the next micro-cycle, so the season's end and race day stay. Planned workouts keep
  their days.
- Deleting a plan asks first and can't be undone; one with completed workouts can only be archived.
- Left for later: a timeline of the whole season, and adding, splitting or deleting cycles. New cycles are left to the plan
  generator (MAC-107).

**Planning tools**, in this order, after the calendar: the workout builder; races and goals; season and cycles; the plan generator.

**Courses** stay out of iCloud. A copied course is stored on the Mac and reaches the iPhone at the next transfer. Until then the
iPhone shows the planned workout (which synced through iCloud) without it.

**Getting plans to the Watch.** As now: the iPhone puts the coming days on the Watch when the app is next opened. A plan made on
the Mac is not on the Watch before that.

**Transfer**

- Pairing is done once: the Mac shows a code, it is entered on the iPhone, and the connection is encrypted from then on.
- When the iPhone app is opened, can reach the Mac and has new workouts, a sheet asks whether to upload them: **Upload** or
  **Not now** (which asks again at the next opening). A setting uploads without asking.
- The first transfer after pairing sends the whole history.
- Maps come after workouts.

## Proposed, not yet discussed

- The sheet is only for what goes **to** the Mac. Courses and map blocks coming from the Mac are fetched whenever the iPhone
  connects, also when there are no new workouts. Big map blocks are asked about first (see "Maps").
- The athlete profile is view-only on the Mac, like the completed workouts.
- One direct link carries workouts, courses and map blocks, so there is one pairing.

## What has to be made

1. **TrainingKit**
   - Open the stores from a Mac app, with the same CloudKit container.
   - Reload when iCloud brings in changes: no observer for remote changes was found in TrainingKit or the app, so a plan made on
     one device may only show on the other after a restart or refresh.
   - Export and import of the local-only records (workouts, deletions, joins, profile), keeping the activity ids, so that plan
     links made on the iPhone resolve on the Mac (MVP2-134).
   - Import `HKWorkoutRoute` (needs the read permission `HKSeriesType.workoutRoute()`, and a one-time pass over the workouts
     already imported), store the route locally and set `Activity.geographicBounds`.
   - A course for a planned workout, in the local-only store. Planned workouts have no course today.
2. **The direct link** (built, in TrainingAppKit: see "The direct link"): still to carry courses.
3. **The Mac target:** project and signing in `project.yml`, TrainingAppKit building for macOS beyond what its tests need (its
   iOS-only code gets Mac counterparts or stays out), the screens above, and a build in CI.
4. **The iPhone side:** pairing, the upload sheet and its setting, receiving courses and map blocks.

## The direct link (MAC-102, MAC-103)

Built 2026-12-03 in TrainingAppKit (`Model/Link`), which both apps share; it needed nothing new from TrainingKit.

**Finding and pairing**

- The iPhone advertises `_training-link._tcp` with Bonjour, under a new random name each time, and listens: only once paired (or
  while pairing), while it looks for the Mac, for at most 20 seconds. The Mac looks for it while Training is open and connects to
  each name once. The iPhone still leads the session.
- The iPhone is the one that advertises because a Mac may be set to announce nothing (`NoMulticastAdvertisements` in
  `/Library/Preferences/com.apple.mDNSResponder.plist`, common in security hardening). The first version had the Mac advertise,
  and on such a Mac the iPhone never found it (found 2026-12-03). The Mac so needs no incoming-connections entitlement.
- The Mac shows a code of 12 characters (Crockford base 32, 60 bits). A six-digit code could be found by trying every one against
  recorded traffic. Both ends derive a key from it by hashing it 100,000 times.
- Every connection is TLS 1.2 with that pre-shared key (`TLS_PSK_WITH_AES_128_GCM_SHA256`): a device without the key gets no
  connection. This suite has no forward secrecy: someone who recorded the traffic and later got the key could read it.
- Each end keeps its pairing in its Keychain, on that device only. The Mac shows the code until an iPhone has connected with it.
  "Forget iPhone" on the Mac makes a new code; "Forget This Mac" on the iPhone drops the key. Workouts already received stay.
- One iPhone is expected. A second one given the same code would be accepted, and would replace the first one's workouts.

**Transfer**

- The iPhone opens a session; the Mac answers with the workouts it has (id and digest) and its copy of the athlete profile. The
  iPhone sends removals, then the profile, then new and changed workouts, newest first, ten to a message. The Mac records each
  message as it stores it, so a broken transfer goes on where it stopped.
- Removing more than 20 workouts is asked about even with "Upload Without Asking" on.
- The Mac mirrors the workouts the iPhone shows. A deleted workout, and the pieces of a joined one, leave the Mac; separating a
  join brings the pieces back. So join and deletion records need not be sent.
- What the Mac can't work out from the workouts is sent beside them (APP-78, protocol 7): the start and duration of each
  joined workout's pieces, and the overlap warnings the athlete dismissed. They are sent whole whenever they differ from
  what the Mac has, without asking, and a dismissal looks for the Mac at once. The Mac stores the dismissals in its own
  local store, so its warnings leave them out; a dismissal can't be taken back. An iPhone with no workouts at all removes nothing.
- Workouts of the last 90 days are compared in full. Older ones are compared by sport, venue, start, duration, distance, linked
  plan and whether it is a calendar import, so that opening the app doesn't read years of samples: a change to an old workout's
  samples alone is not noticed.
- The Mac's digests describe its own stored copies, not what was sent: what a list shows for every workout, and everything
  for those of the last 90 days. A copy that changed on the Mac (a second copy of the app wrote back an older one, losing a
  title given on the iPhone) is so sent again; before, the Mac reported what it had been sent and the iPhone took it for up
  to date for good (MAC-103 fix). Best efforts are left out of the digest: each store works them out from the samples, and
  two builds that work them out differently would otherwise send every recent workout at every session.
- Editing a workout on the iPhone, or linking or unlinking its plan, looks for the Mac at once, as an import does
  (`MicroCycleViewModel.activityChanges`).
- When the background series backfill fills in elevation, cadence, running dynamics or power of earlier workouts
  (IOS-127 to IOS-129), the app looks for the Mac again while it is on screen (`.trainingAppDidFillSeries`), as after the
  route catch-up. Only the workouts of the last 90 days are sent again this way: an older workout's new samples aren't
  noticed (see above), so their power doesn't reach the Mac.
- The Mac stores workouts in the local-only store and marks its saved fitness figures stale. It keeps the profile and the record
  of what arrived in files of its own, outside backups: saving the profile through the store would also write the synced
  preferences.

**On the iPhone** (More ▸ Integrations ▸ Mac): pairing, "Upload Without Asking", "Upload Now" and "Forget This Mac".
The check for the Mac runs when the app is opened and after an import, only while the app is on screen. The screen stays on
during an upload. If the Mac lacks something, a sheet asks **Upload** or
**Not Now**. A Mac that isn't there is passed over silently.

**Routes** (MAC-108, built 2026-12-07; link version 2, so both apps must be updated together):

- An import reads each new workout's route (`HealthKitActivityImporter` with the route store); the routes of earlier workouts
  are read after each import, 50 workouts a pass in the background, until none are left
  (`TrainingAppEnvironment.catchUpRoutes`, `RouteCatchUpSchedule`, TrainingKit's `TrainingModel.catchUpRoutes(using:limit:)`).
  When that stored routes, the app looks for the Mac again while it is on screen, so they don't wait for the next opening.
  Installs that connected before routes were read are asked with the "Allow routes" banner.
- An athlete who refuses routes and allows them later in the Health settings gets them only with Force Full Resync: the
  workouts were marked as without a route, and HealthKit doesn't tell an app that read access changed.
- A route found later gives its workout bounds, which changes the workout: the workouts of the last 90 days that get a route
  are sent to the Mac again once, in full.
- The Mac's answer lists the workouts it has a route for. The iPhone sends the routes the Mac lacks after the workouts, four to a
  message, newest first. Routes of workouts already on the Mac go without asking; the sheet only asks about workouts.
- A removed workout's route leaves the Mac with it. Routes are not counted in the upload's progress.
- Courses for planned workouts and races are IOS-159 (below); they go between the two over the link (MAC-108, link version 5,
  so both apps must be updated together). Each check and upload compares the iPhone's courses and deletions with the Mac's
  (`CourseSync`): what is newer on one side, or missing on the other, is sent there; a deletion goes across; when both
  changed a course, the later change wins, and a course changed after the other side deleted it comes back. A course keeps
  the time of its last change, so the next comparison finds them alike. "Later" is by each device's own clock, which are
  set by the network and agree to well within the time between two edits by hand. This runs without asking, as courses are small and
  the athlete's own; the iPhone reloads when courses arrived, the Mac's calendar when they reached it. Never through iCloud.
  A copy of a done workout without a course, whose activity has a route here, asks whether the route becomes the copy's
  course (IOS-164, below).

**Courses** (IOS-159, see `courses.md`): the library panel has a fourth side, Courses, with the courses by name and length,
a search field, and a "+" that adds one or more GPX files; GPX files dropped on that side are added too, and the last one
added is selected. A click shows a course in the inspector (`CourseInspectorView`): its name, saved on Return or leaving the
field, its map and Elevation cards, which open larger in a sheet, and Delete, which asks first (also from the row's menu and
the Delete key) and takes the course off its plans and races. The race inspector has the Course row, and the inspector of a
plan not yet done shows its course (its own, else its race day's) below the steps; the plan's Course row comes with the
iPhone's form (IOS-158). A plan copied with Option keeps its course. Courses aren't undone with Command-Z.

A course from a done workout's track (IOS-164): "Save as Course" in the card's menu and under the route in the inspector
makes one, named as the card is, and selects it; the "+" of the Courses side has "New Course from Activity…", a list of
the last year's workouts with a route. A copy of a done workout without a course (a drag, Option or "Plan Again a Week
Later") asks "Use the route of … as the course?" when the workout has a route here: "Use Route as Course" makes the
course and gives it to the copy, which Command-Z takes back (the course stays); "No Course" leaves the copy without.

Drawing a course (IOS-162, APP-84): the "+" of the Courses side has "Draw New Course", and a course on the map an "Edit
Course" button. Both draw in the main content, with no sheet and no Save or Cancel (`CourseDraft`): a click adds a point
along the paths, a click on a point selects it and the next click moves it, Delete removes it, Command-Z and
Shift-Command-Z undo and redo (see `trainingApp-design.md`). A new course starts where the map last looked and is saved
from its second point, as "New Course 1", "New Course 2" and so on; either kind is saved again at every change of its
line or name, and an existing one is not written until something changes. Undo lasts only while the drawing is open.
The inspector (`CourseDrawingInspectorView`) has the course's name, editable as on a saved course, its length, Follow
Paths, Delete Point, Undo and Redo (the map has no bar under it), the elevation profile, climbs and grade zones, and
Delete Course, which is also how a new drawing is cancelled. The drawing is finished by going to the plan, opening or
selecting something else, or Escape, which shows the finished course.

**On the Mac:** an iPhone button above the calendar shows the code or the pairing; a bar shows an upload coming in. A new profile
gives the calendar a new model, with the athlete's zones, week start and time zone.

## Maps (MVP4-106)

With the routes on the Mac, the Mac can work out which map blocks the athlete needs and build the missing ones ahead (as
`geomapkit build-region --tiles` does, from Geofabrik). The iPhone fetches the blocks it lacks, and they join the one map
(MVP4-104).

A north-western Europe set on the Mac (709 blocks of zoom 8, areas of very roughly 100 km, 21 GB) has a median block of 9 MB and a
largest of 1 GB; the blocks round Utrecht are about 50 to 500 MB. So the iPhone shows the sizes before the first download of a
block and asks before a big one. A zoomed-out view over many single blocks reads their base cells (the set's coarse levels are not
sent in the first version).

**Decided 2026-12-07:** blocks of zoom 9 (about 40 km, roughly a quarter of a zoom-8 block: some 15 to 125 MB round
Utrecht); the Mac builds the missing blocks by itself while it is open; the iPhone fetches new blocks quietly up to 200 MB in
a session and asks above that.

**Built 2026-12-07, the Mac's part:**

- `MapBlockNeeds`: the blocks within 10 km of a route, as tiles of zoom 9, and the holes they enclose (MVP4-108, decided
  2026-12-08; before that only the blocks a route passed through, which left the map cut off in straight lines next to a
  route). The 10 km adds a neighbouring block only where a route is near an edge, about twice as many blocks (estimated, not
  measured on a real history). A hole is
  filled up to 9 blocks; a larger enclosed area, inside a very long round tour, is left. Zoomed-out levels are still not
  built or sent.
- `MacMapsModel`: when the app opens and when routes come in, it lists the blocks the stored routes need, compares them with
  the block set's manifest and builds the missing ones, four at a time (GeoMapKit builds at most four blocks at once): the
  blocks asked for first, then those of the courses (IOS-160; the soonest planned workout or race first, then the courses
  not planned), then those of the newest workouts (MVP4-107, part d). A filled hole goes with the newest of the blocks round it, so a gap next
  to a recent workout is filled along with it (MVP4-108). Each batch's blocks are built as soon as its region files are there (the next batch's download
  runs beside the build, see "Route maps on the Mac"), so the first maps are there long before the last, and the iPhone
  can fetch what is done. The list is made anew before each batch, so a workout that
  arrives during a long build is next. A failed batch doesn't stop the next, and the status bar says how many blocks
  couldn't be built while the rest goes on; two failed batches in a row end the run (no network, say), routes that came in
  meanwhile included, and the next update (the next routes, the next opening) tries again. When the run ends after a
  failure, the status bar shows the last error.
- A block without map data (open sea, a ferry's crossing) is remembered in `empty.json` beside the manifest and not tried again.
- `GeofabrikMacBuilder` (macOS only; GeoMapKit's `MapBuilder` and `Regions` are linked into the Mac app only): downloads the
  Geofabrik region files into Application Support/Maps/Sources and keeps them for the next blocks, then builds the blocks into
  one block set in Application Support/Maps/Blocks, as many at once as `BlockRequest.recommendedJobs()` allows. GeoMapKit checks
  the free space before downloading and fails with a message when there isn't enough.
- The status bar shows "Downloading OpenStreetMap data for map blocks 5–8 of 30… 35%" (no percentage when a file's size is unknown)
  and then "Building map blocks 5–8 of 30… 40%", after a bar that fills as each phase goes on (a spinner while the percentage is
  unknown): the download can be several gigabytes and take hours. After a failed batch it adds "(4 couldn't be built)".
- Showing the blocks on the Mac: built 2026-12-09, see below.

**Built 2026-12-07, the iPhone's part** (link version 3, so both apps must be updated together):

- Each check of the Mac also asks for its block list (the manifest without coarse levels and source files). A block is
  fetched when the iPhone lacks it, or when its size or build date differs.
- Fetching follows the upload (or a check that found nothing to upload), in a session of its own. A block's file goes in parts
  of 4 MB, because a block can be larger than one message may be, and is stored once it is whole: a connection that breaks
  keeps the blocks before it.
- Up to 200 MB is fetched unasked each time the app is opened. If what is missing is more than is left of that, an alert asks
  for all of it, with the size; after "Not now" it is not asked again until the app is opened again, and More ▸ Mac keeps a
  "Download Maps" button. "Not now" to the workout upload still fetches maps that fit what is left of the 200 MB; more
  than that waits. A download asked for while the iPhone is busy with the Mac follows once it is done.
- `MacMapBlocks`: the blocks form one block set, "From Your Mac", in Application Support/Maps/Built (out of backups), which
  is linked into the map library and so is part of the one map (MVP4-104). Deleting that map deletes the files, and they are
  fetched again.
- The screen stays on during the download; progress is on More ▸ Mac. The Mac's status bar says it is sending maps.

**Built 2026-12-08, asking for a missing map** (MVP4-107; link version 4, so both apps must be updated together):

- Opening a workout on the iPhone notes the blocks its route needs that haven't come from the Mac (`WantedMapBlocks`,
  kept in Application Support/Maps/wanted.json until they have).
- The next check of the Mac sends that list. The Mac puts those blocks at the front of its queue, ahead of the newest
  workouts' (`MacMapsModel.request`), also when it has no route for them. The iPhone fetches them first, and those that
  fit what is left of the 200 MB it fetches unasked, even when the rest is too much and is asked about, or was declined.
- The activity sheet's "not on any of your maps" message says the Mac is asked only on a paired iPhone.
- The Mac keeps no list of its own: the iPhone asks again at each check until it has the blocks.
- The Mac still builds the whole history by itself (decided 2026-12-08). Asking from the Mac, by opening a workout there,
  waits until the Mac shows a workout's map.

**The main view** (2026-12-22): the toolbar switches the middle of the window between Plan (graphs and calendar) and
Map. The map shows the route of the workout, or the course, in the inspector, also after another is picked there.
With nothing to show it has no track: it opens where a map was last seen (`MapCamera`), else where the Mac is, else
where the latest workout with a route started, with a dot for the Mac and a button to centre on it. A click on the
inspector's map or on a course in the sidebar switches to it. While the main map is up, only it zooms in on a pick;
the inspector's small map marks the pick and the pointer on the whole route. The
main map goes to what is picked in the inspector (a split, step, climb or best effort) and marks where the pointer is in
its graphs, as the inspector's small map does; it can still be panned and zoomed. A course is changed there too (Edit
Course, then Cancel or Save under the map; meanwhile no other course is opened from the sidebar and the course can’t
be deleted), so the course panel has no map of its own, only the name, the elevation
profile, climbs and grade zones, and Delete. The library and inspector stay; the month buttons and Graphs are off in the
Map view.

**Built 2026-12-13, the workout info panel** (MAC-112, choices made 2026-12-13): the inspector on a workout is the iPhone's
activity view (IOS-117 to IOS-141) or Planned Workout view (IOS-166 to IOS-169), one icon tab per section, in a segmented row
like the sidebar's, at the leading edge, with the tab's name as its tooltip:

- **Above the tabs' content, on every tab:** the tab bar, and under it the map and the elevation profile (a click shows
  the Elevation tab): a done workout's route, or a plan's course. The map is a picture in the workout's chosen or
  automatic look (by the clock for a plan), without labels, with the short "© OpenStreetMap" credit that leaves after a
  few seconds; a click shows it in the main view. It fades into the background under the profile and the first cards
  (changed 2026-12-22; its size and scrolling are under "Laptop screens and text size").
- **What is picked in a tab shows above it too** (2026-12-13): a step, a climb or descent, a split or a best effort is
  marked on the profile and as a blue stretch on the map (`WorkoutPanelHighlight`); leaving the tab takes it away. A step
  of a plan is placed by its expected time (2026-12-22). The map moves to the picked stretch, easing
  in and out over half a second (`RouteMapFocus`), and back to the whole route when nothing is picked. The moment under
  the pointer in a tab's heart rate, pace, power, elevation or running dynamics chart shows as a dot on the map and a line on the
  profile; on the Running Dynamics tab the line and the value show in all its charts at once. The stretch on the map is
  worked out when the pick changes, and only the map's dot and the profile's line (`panelHoverLine`, over the chart) are
  drawn again as the pointer moves, not the panel or the profile's points. A course's stretch and dot are placed by
  their share of the course, as on the iPhone (`CourseRouteLine`), so they land where the profile marks them.
- **The map type** chosen on the iPhone (IOS-149) is saved with the activity (`Activity.mapType`, TrainingKit) and comes to
  the Mac with the workout, as a title does: for a workout of the last 90 days at the next upload. The Mac doesn't choose
  one, since completed workouts are changed on the iPhone. A choice that couldn't be saved is saved again at the next launch (`needsSavingAgain`). Automatic is saved by name (`automatic`), since a rebuilt join takes its pieces' look where the join has none. The iPhone saves the choices it kept on the device before,
  once, at launch.
- **The ⋯ menu** at the end of the tab bar: Save as Course for a done workout with a route, Delete Planned Workout for a
  plan that can still be changed (undone with Undo, as the Delete key).
- **A done workout:** Summary (name, sport in the intensity's colour, date, tags, weather, the details grid, notes, the plan
  it completes), Heart Rate, Pace or Speed (with the best efforts, as the iPhone's pace card; the splits are on their own
  tab, in the iPhone card's graph), Splits, Power (IOS-131), Elevation, Steps (the plan against what was done),
  Running Dynamics or Cadence; each tab is there only when the workout has something for it. View-only, as before.
- **The planned workout card** (APP-76): a done workout linked to a plan shows the iPhone's whole planned workout block on its
  Summary tab: the card (the plan's figures against what was done, completed and on target), the step bars over time, the
  steps table and Matched Workouts, the template's earlier runs (`ActivityPlannedWorkoutBlock`,
  `TemplateProgressLoader.load(forActivity:)`, read again after a reload or a new plan link). A click on the card opens the
  Steps tab. Without the plan's steps it keeps the one line naming the workout.
- **Overlap, plan suggestion and joined** (APP-78): a done workout's Summary tab also says what the iPhone's cards say, to
  read only: that it overlaps another workout (left out when dismissed on the iPhone), that a plan of its day may be the
  one it was done for (when it is linked to none), and the parts a joined workout was made from. Resolving, linking and
  undoing a join stay on the iPhone.
- **A plan:** Summary (name, sport, day, tags, the Expected grid, then the sheet's fields, each change saved as before),
  Steps, Elevation (with a course) and Expected Time in Zones. A plan done and not uploaded shows no fields.
- The tab chosen stays chosen from one workout to the next (`workoutInfoTab`), and falls back to Summary where the workout
  has no such tab. The tabs are the iPhone's detail screens themselves; in the panel they leave the window's title alone
  (`isInWorkoutInfoPanel`), and a Mac list's footers get room for a few lines (`wrapsInListFooter`).
- No weather forecast for plans on the Mac yet: WeatherKit isn't set up there (`plannedForecasts` is `nil`).

**Built 2026-12-09, route maps on the Mac** (MVP4-107, part b, and the rest of MVP4-107):

- The workout inspector shows a completed workout's route on a map at the top (220 points high, still, so it doesn't take the
  inspector's scrolling); a click opens it in a sheet to pan and zoom. A joined workout shows the routes of its parts.
  The iPhone's activity sheet and the inspector make the map the same way (`ActivityRouteSource.map(activityID:parts:)`).
- The map is the Mac's own block set, linked into a map library of the Mac's own (Application Support/Maps/Library, the same
  `MacMapBlocks.show(in:)` as the iPhone) with the world overview under it. It is linked again after each batch, so a map that
  was being built shows once it is done; a map the athlete moved stays where it was (`RouteMapViewModel.keep`), unless its
  view changed size. The Mac app has the `com.apple.security.files.bookmarks.app-scope` entitlement for
  that link.
- Opening a workout puts the blocks its route needs first in line (`MacMapsModel.want`), and starts a build when none runs.
  Until they are built the inspector says the map is built next. Blocks asked for leave the front of the line once they
  were tried, so one that keeps failing doesn't hold up the rest.
- The next batch's region files are downloaded while a batch builds, once that batch's own files are there, so two
  downloads never fetch the same file. The batch after is still chosen anew; files downloaded for another are kept. If that
  download is still running when the batch is built, the status bar shows it as the next batch's download.
- Building pauses on a metered connection, in Low Data Mode, with less than 5 GB free (`SystemMapBuildConditions`) and at
  launch until the network has been reported; the status bar says why, with the blocks that couldn't be built so far. A
  change of network ends the pause; otherwise it looks again after 15 minutes. The download ahead isn't started during a
  pause. It can't be turned off.

**Heights** (IOS-163; link version 6, so both apps must be updated together; see `courses.md` part 9):

- After each batch of blocks, and when the app opens, every built block without heights gets a height grid
  (`MacHeightsModel`): the Copernicus DEM GLO-30's squares of a degree it touches are downloaded into Application
  Support/Maps/Elevation (10 to 40 MB each, kept like the region files, as neighbouring blocks need them again; a square
  that is all sea has none and is remembered in `sea.json`), and GeoMapKit's `HeightGrid` of the block is written to
  Maps/Heights (about 1 to 2 MB, listed in `heights.json` with when it was made). The courses' blocks go first. It pauses
  as the building of blocks does, and a block that fails is tried again at the next run.
- Then every course with points that have no height, and whose points all lie on grids that are here, gets its heights
  (`CourseHeights.fillAll`) and is saved, which sends it to the iPhone as any change; also after courses came from the
  iPhone.
- The iPhone's check also asks for the list of grids (`listHeights`); after the blocks are dealt with, the grids of the
  blocks it has that it lacks, or that were made again, are fetched without asking (`sendHeights`), as blocks are, but
  being small, they aren't asked about.
- The same grids shade the land and draw contour lines on every map (IOS-165, `hill-shading.md`); the View menu has Hill
  Shading and Contour Lines, each on until turned off. Grids made after a batch draw the maps again.

## Built

2026-12-03, MAC-100 and MAC-101:

- The `TrainingMac` target (`project.yml`, `macOS/`), sandboxed, with the iPhone app's bundle id and CloudKit container; CI builds
  it without signing. It may read the files the athlete picks (`com.apple.security.files.user-selected.read-only`): without
  it macOS stopped the app when the GPX picker of the Courses side opened (IOS-156 fix, found 2026-12-13); a dropped file
  needs no entitlement.
- `PlanningSession` opens the same two stores as the iPhone app (`TrainingAppEnvironment.openModel`), without HealthKit or the
  Watch. It never saves the athlete profile: it runs on a blank placeholder until the iPhone's profile arrives over the link.
- Reloading after an iCloud import (`CloudImport`), on the Mac and the iPhone; the Mac also reloads when it comes to the front.
  Opening the stores starts an import that can end before the calendar is on screen, so the Mac counts finished imports from
  before they open (`CloudDownloadStatus`) and reloads when the calendar was read at an older count.
- `MonthCalendarView` and `MonthCalendarViewModel`: whole weeks from the athlete's first weekday; planned, missed, "done, not
  yet uploaded" and completed workouts; races by name; weekly totals of what is planned and done (missed ones count in neither,
  a week with a plan not uploaded says "Incomplete"); workouts dragged to today or later, keeping their time of day (moved, or copied
  with Option held; done plans are always copied, without their link; a copy keeps the plan's course, IOS-159); a
  click selects a workout, and the inspector (`WorkoutInspectorView`, toolbar button or Option-Command-I) shows all its
  details: for a plan its day, expected figures, load and steps; for a completed workout its figures, load, heart-rate and
  pace charts, time in zones, and the planned steps with what was done in each. A click beside the workouts or Escape
  deselects. A selected plan stays selected when its completed workout arrives (MAC-104).
- The inspector shows a plan not yet done, or missed, as the fields of the iPhone's sheet (name, venue, date, parameters,
  load, guardrail warnings) on its Summary tab (MAC-112, below). There is no Replace Workout (changed 2026-12-14): the plan
  is deleted and a new one added. The course is a row of the Workout section, with a small add-from-GPX button after its
  picker (`CoursePickerRow`, compact); the iPhone's sheet keeps both as they were. Each change is saved when it is finished: a slider let
  go, a date or venue picked, Return or leaving the name or load field. A plan changed elsewhere in the meantime is not
  overwritten, and the fields then show what is stored. **Delete** is in the workout's context menu and on the Delete key,
  and keeps the workout in the library. Nothing is sent to the Watch from the Mac (MAC-104).
- A workout is planned for today or later from the "+" a day shows under the pointer, a day's context menu, or the
  sidebar's "+" menu (Command-N, which works with the sidebar hidden too: today, or the first day of a month ahead). The inspector then offers the date, the best workouts for
  the day and the library with a search field, and the calendar outlines the day. Picking a workout plans it at once with
  its values and selects it, going to its month if needed (MAC-104).
- The workout library (`WorkoutLibraryPanel`, toolbar button or Option-Command-L to hide) lists the built-in workouts and
  the athlete's own by sport, with a search field; the line right of it drags it wider or narrower (190 to 460 points,
  remembered, and never taking what the calendar needs). One dragged onto today or a later day is planned there at once with
  its default values, and selected. A click shows the workout in the inspector (default title, expected load, use in the
  plan, parameters, steps) with **Plan Workout** (today, or the first day of a month ahead), which a workout's context menu
  has too. Workouts can't be made, changed or deleted on the Mac yet (MAC-104).
- Planning, changing, moving, copying and deleting plans are undone and redone with Command-Z and Shift-Command-Z (the
  window's `UndoManager`, `MonthCalendarViewModel+History`). Changes run one after another. An undo never overwrites a plan
  that changed since, here or on another device. A new athlete profile from the iPhone starts the calendar and its undo
  history afresh (MAC-104).
- A status bar below the calendar (`CalendarStatusBar`) says when something downloads from iCloud or comes in from the
  iPhone, and what last went wrong. It is always there, empty otherwise, so that the calendar keeps its size.
- The graphs above the calendar (`FitnessGraphPanel`, toolbar button or Command-G to hide), over the weeks of the calendar
  and two before and after, on the same days and growing with the window: form against its zones (in the text colour,
  white in dark mode); monotony as a red line over three zones, varied up to 1.5, even up to 2 and monotonous above, of which only the last is
  coloured (2 is TrainingKit's
  limit, 1.5 the app's own mark), with gaps where a week of rest or equal days has no figure and an axis that stops at 6;
  and daily load as bars (planned wide, performed narrow) against an axis of its own, with fitness and fatigue as lines
  against another. Races marked, this week shaded, projected days dashed, and today's figures above (for a month long past, its last day's, with the date). The iPhone's charts
  and these split the load with the same function. From the day of the earliest plan done and not uploaded, all are shaded
  and a line of text says so; such plans are looked for up to half a year before the graph, by when a missing workout
  hardly counts.
- A debug build started with `-sampleData` runs on made-up workouts and plans in memory.

**Seen working (2026-12-03, signed, run from Xcode):** the planned workouts arrived through iCloud. The first download took about
12 minutes: the zone's history holds well over 100,000 deletions of activity and fitness-metric records from before MVP2-131,
which the Mac reads and skips. Without heart-rate zones (no profile
on the Mac) the planned runs show a duration and no distance.

A plain drag moving and Option-drag copying were seen working. Moving and copying are also in each workout's context menu (to
today, a day or a week later), for the keyboard and VoiceOver.

**Not verified:** the download notice has not been seen in the running app (what is behind it is tested). A build run from Xcode
uses CloudKit's development environment, so it shows an iPhone's data only if that iPhone's app was installed the same way.

**Seen working:** the graph on made-up data and on an uploaded history (2026-12-03).

**The step builder** (MAC-104) makes and changes the athlete's own workouts. It is the iPhone's creator
(`trainingApp-design.md`, "Structured Workout creator") in a sheet, with the same fields, step cards, parameters and "To Fix"
list, and it saves with a **Save** button, unlike the inspector; **Cancel** (or Esc) asks before discarding changes. It opens
from the "+" in the sidebar's icon row on its Workouts side (⇧⌘N; beside the search field until
2026-12-05), and from a workout's context menu in the library or its inspector:
**Edit…** for the athlete's own, **Duplicate…** for any (built-in workouts can only be copied). The saved workout is selected in
the library. **Delete…** is in the context menu of the athlete's own workouts and asks first, since it can't be undone; plans
made from a deleted workout keep it. Deleting a workout that no plan uses also clears the undo history, so that an earlier
deleted plan can't come back without it. What differs from the iPhone: steps and repeats are reordered by dragging them straight
away, Control-click gives Move Up, Move Down and Delete, and a number being typed is taken over when Save is clicked.

**Races and goals** (MAC-105, 2026-12-04; moved to the Plans side on 2026-12-05). The Races & Goals side of the left panel listed the races to come with the time left
(nearest first), the past ones folded away (latest first) and the goals by name. A click on a race shows its
month and the race in the inspector. A day shows each race with its A, B or C mark, the most important first. **New Race** is in
a day's context menu (today or later) and, with **New Goal** and **New Training Plan**, in the sidebar's "+" menu; the cursor
goes to the name. A new training plan is an empty draft without phases or cycles, and making it isn't undone: it can be
deleted. The inspector saves each change when it is finished, as for a plan. What can't be read (an unfinished target, a past date
for a race) is left as it was and listed under "Not Saved Yet", and the rest is saved. A past race can be changed and deleted;
its date can only become today or later. A second click while one is being made makes nothing. Delete is in the context menus and on the Delete key, without a question, and making,
changing, moving and deleting are undone and redone. A race or goal changed elsewhere is not overwritten. "Predicted from
Fitness" is offered only to a race that already has it, since nothing predicts yet. Deleting or moving a race leaves a training
plan built towards it as it is. The iPhone can still only add races, and shows no goals.

**Seen working** (a copy of the debug build on made-up data, 2026-12-04): the lists, opening a race and a goal, a new race and
its name saved, Command-N, and deleting a goal and undoing it. The athlete then confirmed that it works (2026-12-04).
**Not tried here:** dragging a race, the context menus, the target and load fields, and races and goals through iCloud. Goals need their CloudKit schema deployed to production before a release build
syncs them (MVP2-139).

**Season and cycles** (MAC-106, 2026-12-04). As decided above, with these details. A phase isn't a stored record: it is the
meso-cycles of one phase that follow each other, so it opens and shows its first month on a click, but has no inspector. The
macro-cycle, the plan's own span, isn't listed. Cycle names are shown without the macro-cycle's name they begin with, and
"Week"/"Micro" is only how they are shown: the stored name stays. A row's figures count the shown plan's planned workouts in
its days, done ones included, and for the plan in use the completed activities (marked ✓), done and planned side by side; a
narrow sidebar leaves out the planned figures beside done ones before it cuts a name short. Only the plan in use highlights today. The filter keeps drafts without workouts. The
sidebar's default width went from 230 to 290 points. A meso-cycle's new phase also goes to the micro-cycles in it that had its
old one. Only a micro-cycle with another starting the day after it can change length, from one day up to both lengths less one;
meso- and macro-cycles whose own boundary lies there move with it, and planned workouts that name one of the two micro-cycles
(`PlannedActivity.cycleID`) then name the one their day is in. Cycles of a plan not in use can be changed from the sidebar, but
have no band. Renaming a plan is undone and redone; activating, archiving and duplicating are not, and activating a plan while
the one in use has completed workouts cancels that one, as on the iPhone. Deleting a plan clears the undo history.

**Seen working** (a copy of the debug build on made-up data, 2026-12-04): the first version's band, a micro-cycle made a day
longer and undone, and the delete question (cancelled); then the Mail-style sidebar: its sections, highlight and figures,
picking a race, a plan and a week, opening a phase and its month, and the filter turned on; on 2026-12-05 the dates, the
stacked figures and the one background under all three sides. **Not tried here:** the context
menus, the Delete key in the sidebar, renaming, activating, archiving and duplicating in the running app (their logic is
tested), light appearance, a window at its smallest with the graphs shown, and cycles through iCloud.
When the shown plan leaves the filtered list, by being archived, another takes its place once nothing is selected. Planned
figures that are forecasts are written like any other; VoiceOver says "estimated". Esc clears a workout search before it
closes the chooser (seen working, 2026-12-05).

The larger calendar fonts and the sidebar without its other dividers were seen on made-up data (2026-12-05); the sidebar's
"+" menu was seen but not opened, and a new training plan not made, in the running app.

**Not yet:** the athlete's synced
preferences before the first upload: without a local profile TrainingKit's `athleteProfile()` returns nothing, so until the
iPhone's profile arrives the Mac uses defaults.

**Found 2026-12-03:** copies made on the Mac were uploaded but didn't show on the running iPhone. The iPhone app's entitlements
had the macOS push key (`com.apple.developer.aps-environment`) instead of `aps-environment`, so the signed app had no push
entitlement and iCloud couldn't tell it about changes. Fixed; the copies showed after installing the fixed build. Changes then
arrived in the running app (seen 2026-12-03).

All three apps are called **Training** where the athlete sees them; targets, schemes and bundle ids keep their names.

2026-12-03, MAC-102 and the transfer of MAC-103: see "The direct link". Tested: the protocol between two stores, a transfer over
a real encrypted connection on one computer (a wrong key is turned away), and Bonjour discovery on one computer (a one-off check). **Seen working:** a real iPhone paired with a real Mac (2026-12-03), with the iPhone advertising, and the uploaded
workouts showed in the Mac calendar. **Not measured:** how long the first upload of a whole history takes, and the comparison on
later openings.

**Issues** (MAC-109, 2026-12-05). A third side of the sidebar, like Xcode's issue navigator, lists what TrainingKit's
`PlanEvaluator` finds in what is planned, from today to the last planned workout (and a race within a week after it), whatever
month is shown: errors (its risks) first, then warnings, each in date order. Days in a row with the same problem are one entry
("22–29 Dec, Form too low") with the value furthest past the limit; form too low and too high are different problems. The
icon is filled while there is anything listed, and the counts stand beside the icons. A click marks the entry's days in the
calendar in its colour, and goes to the month it starts in when none of them is in view; leaving
the side removes the marks. Form on race day is an entry for each race. Checked again after every change and download. The fitness before today comes from the metrics cache, as the graphs' does. Rest after the plan's
end isn't reported as lost fitness, so the workout inspector, which looks two weeks past a workout, can warn about days the
list leaves out. A run done but not uploaded counts as planned for the longest-run rule, and a note at the bottom says the
check may be off. The paradigm rules (hard-session spacing, hard sessions per micro-cycle, intensity distribution)
run for an active plan that was generated (APP-10, 2026-12-26): it keeps its paradigm. A plan made by hand, or generated
before that, has none. Only the planned runs' intensities are known, a done run counts as easy, so too many hard sessions
in the micro-cycle under way counts what is left of it, and the intensity distribution is judged only for micro-cycles
that begin after today. A draft's preview and the planned workout sheet don't run these rules.

Low form is an error on a training day and a warning on a rest day or a day with only short recovery running (KIT-41).
A tired stretch stays one issue, listed as an error when any of its days is one; the calendar marks each day by its own
severity.

**Running days** (KIT-36, 2026-12-25). A planned run from today on that doesn't fit the athlete's running days (a day they
can't run, a kind of run the day doesn't allow, a long run with no part of the day for it, more runs than wanted) is a
warning, here, in a draft's preview before it is activated, and in the planned workout sheet for that workout's own day.
Preferably free days aren't checked.

**Seen working** (a copy of the debug build on made-up data, 2026-12-05): the empty side with the upload note, a block of hard
days listed as three grouped errors, and a click marking its days. **Not tried here:** warnings beside errors, an issue in
another month in the running app (tested), light appearance.

**Selected and marked days** (MAC-111, asked for 2026-12-05). A click on a day selects it (shaded in the accent colour); Shift
selects from the day clicked before to this one, Command adds or takes out a day. A click on a week's totals selects its seven
days, with Shift and Command likewise; Command on a week that is selected in part first selects all of it. Esc clears the
selection. Days are selected *instead of* a workout, race, goal, plan or cycle, never together with one, so the inspector and
the Delete key always mean one thing: Delete does nothing to selected days, and their workouts are left alone. Planning on a
day, or picking anything else, takes the day selection away; it survives going to another month. The graphs shade the selected
days across all three charts. The days of the issue picked in the Issues side are shaded there too, in its colour with a line
at either end; as before, leaving that side removes that issue's marks. The workout shown in the inspector has a dot on its day
on the form line, the monotony line, the fitness and fatigue lines and the day's load bar (performed for a done workout,
planned for one to come; the bar holds all of the day's workouts). A figure the graphs lack for that day has no dot, and a
workout outside the weeks shown, as after going to another month, has none at all.

A selected meso- or micro-cycle has its days shaded as selected ones, in the calendar and the graphs, and the totals of the
weeks it covers whole with them. The inspector and the Delete key still act on the cycle. Shift and Command on a day or week go
on from the cycle's days, which makes them an ordinary day selection. The shading stays within the calendar: it does not run
on under the sidebar or the inspector.

Every day with an error or warning has an icon beside its date, whichever side of the sidebar is shown, also when it is put
away: a red octagon for an error, a yellow triangle for a warning only. Its tooltip and VoiceOver label list the issues. They
are those of the Issues side, so only from today on, and the tooltip ends with that side's note when the check may be off. A
check that fails is said in the status bar, since days without icons would read as nothing being wrong. A week's totals name
their week in the tooltip and to VoiceOver.

**Seen working** (a copy of the debug build on made-up data, with heavy weeks added for the check, 2026-12-05): selecting a day
and a week with their shading in the graphs, Esc, a workout's dots, the red icons with the sidebar on Plans and put away, and a
picked error shaded in the graphs; a micro-cycle picked in the calendar and a meso-cycle picked in the sidebar shaded in the
calendar and the graphs, and a selected week ending at the calendar's edge. **Not tried in the running app:** Shift- and Command-clicks (tested), a yellow icon, the
tooltip, selection by VoiceOver, light appearance, a window at its smallest.

## The server for Claude (KIT-14)

`TrainingServer` runs TrainingKit's local server inside the Mac app, so Claude can read the training data through the stores the
app already has open. Its design and security rules are in TrainingKit's `docs/design/training-mcp-server.md`.

- Off by default. **Training ▸ Settings** (`ServerSettingsView`, KIT-18) switches it, shows the state and port, and shows,
  copies and replaces the token. The choice is kept in the default `trainingServerEnabled`; the first time, a dialog says
  what switching on means. A new token restarts the server, which disconnects clients.
- Listens on `127.0.0.1:8765` only, so the entitlements include `com.apple.security.network.server`.
- The read tools and the draft tools (KIT-20, below), on the model the window shows, with the athlete profile the iPhone
  sent. Without a profile, a call says to
  link the iPhone, instead of answering with the placeholder's thresholds.
- Which tools there are comes from TrainingKit's `ToolRegistry`, so a new one arrives with a new pin; `get_workout`
  (KIT-29) gives the steps of library, planned and drafted workouts.
- Every result says how current the data is (KIT-25, `dataAsOf`): the newest activity's start, and when a session with the
  iPhone last ended well (`MacLinkViewModel`, kept in the default `macLinkLastLinked`; a session that brought nothing counts).
  It is left out until such a session has happened. It doesn't say the Mac has everything: the iPhone also connects only
  to compare, and the athlete can decline an upload.
- The token is made on first use and kept in the Keychain.
- **Show Requests…** lists what clients asked for (KIT-23, `ServerRequestsView`): the time, the tool, its arguments with free
  text redacted, and how many bytes were sent, newest first, with Clear. The last 500 are kept in
  `Application Support/TrainingServer/tool-calls.json` in the app's container; results are never kept. It is there while the
  server is off too.
- A failed start (the port taken), or a listener the system ends later, is kept in the server's state, which Settings shows,
  and logged.

**Seen working** (debug build on sample data, 2026-12-22): the sandboxed app listens on `127.0.0.1:8765`; requests without the
token, with a browser `Origin`, with a foreign `Host` or over the network address get nothing. A tool call with the right token
is covered by tests only.

### Approving Claude's draft (KIT-20)

The server also serves the draft tools (TrainingKit's `training-mcp-server.md` §5). `DraftSession` holds the one `PlanSandbox`
of the server session and reads it again after every tool call.

- While there is something drafted **and the server is on**, a banner above the calendar says so and pushes it down. **Review…** opens a
  sheet with the planned workouts added, changed (with what they were) and removed, and the cycles; a workout Claude made
  shows its steps. A new plan says that approving makes it the current plan and keeps the old one.
- **Approve** writes the draft to the app's stores and reloads the calendar; **Discard** (asked once) drops it; **Later**
  leaves it waiting. Approving is refused if the draft or the plan changed after it was shown, and says why.
- Nothing is scheduled on the Watch from the draft: the iPhone gets the approved plan through iCloud like any other change.
- Switching the server off drops the draft, as does quitting. Making a new token doesn't.

## Build order

1. Mac target with the calendar on the synced planning data (MAC-100, MAC-101).
2. Direct link, workout transfer and the history in the calendar (MAC-102, MAC-103). This completes the first version.
3. Workout builder, races and goals, season and cycles, plan generator (MAC-104 to MAC-107).
4. Routes and courses (MAC-108), then maps (MVP4-106). Whether these go before or between the planning tools is open.

## Limits

- The direct route works only with the Mac app running and both devices on the same network. Nothing is transferred in the
  background in the first version.
- The Mac's history is as old as the last transfer.

## To decide

- When routes, courses and maps are built relative to the planning tools.
- Whether routes and courses on the iPhone must be kept out of the iCloud device backup (check how the local-only store is
  treated now).

## Laptop screens and text size

The window fits a laptop's screen (about 1500 × 950 points) without giving up the calendar on a large one. The rules
are in `MacLayout`:

- The calendar always fills the window and never scrolls. The graphs do the resizing: with their figures and names
  they take a quarter of the height, and less when the weeks need more. Where the charts would be under 150 points,
  monotony's chart and the charts' names make way, and form and load shrink down to 100 points.
- The graphs and the calendar are a split view: the bar with a grip between them is dragged to share the height between them and the calendar; the height is remembered, and
  a double-click goes back to the quarter. The weeks keep at least 86 points each. The toolbar's Graphs button (⌘G)
  hides them.
- The calendar is at least 700 points wide, so seven days stay readable. The library and inspector give way first.
- The inspector's tab bar is at its top, see-through, with the map behind it. Under it the map is a square as wide as the inspector (less where the tabs
  would keep under 200 points), with the profile under it. The map runs on behind the profile and the first cards, fading into the background. It can't be panned or
  zoomed. Scrolling up in the inspector first shrinks it, by no more than what doesn't fit and to 150 points at the least,, zooming out to keep the route in view, and
  scrolling down at the top of a tab grows it again. It otherwise moves only to a picked split, climb, best effort or step. A step of a plan with a course is placed by its
  share of the expected time, so that stretch is an estimate.
- The inspector's charts follow its height, up to the sizes they had before.

View ▸ Make Text Bigger (⌘+), Make Text Smaller (⌘−) and Actual Size (⌘0) set the app's text from 80% to 150%,
remembered on that Mac. macOS has no Dynamic Type, so views use `appFont(_:)` rather than `font(_:)`; on the iPhone it
is the plain font. Toolbar, menus and system controls keep their own size.
