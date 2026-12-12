# Courses (IOS-156 to IOS-164)

**Status:** plan agreed 2026-12-12. Built: IOS-156 (TrainingKit#180, merged 2026-12-12); IOS-157 (#310, merged 2026-12-12; the shared views, see `trainingApp-design.md`); IOS-158 (#311, merged 2026-12-12; the iPhone); IOS-159 (#312, merged 2026-12-12; the Mac, see `mac-app.md`); MAC-108's course sync (#313, merged 2026-12-12; link version 5, see `mac-app.md`); IOS-160 (#314, merged 2026-12-12; part 6); IOS-161 (GeoMapKit#161, merged 2026-12-12; part 7); IOS-164 (part 10, #315, merged 2026-12-12); IOS-162 (part 8, #316, merged 2026-12-12); IOS-163 (part 9, built 2026-12-12). Takes up the part of MAC-108 still to do (courses for planned
workouts, sending them between Mac and iPhone) and the MVP4-101 item "a planned route or course on the map". WATCH-136 and
WATCH-150 (the Watch's course map and elevation graphs) build on this later.

## Need

The athlete has routes for coming runs and races as GPX files, or wants to plan one on the map. A route attached to a
planned workout or a race lets the Planned Workout view show its elevation (the same Elevation card as a done workout) and
its map. The map of the area must be on the device in time, so the course's area is fetched as soon as possible.
Everything works on the iPhone and on the Mac.

## Decisions

- A **course** is a route for a run still to come: a name, a line of points (latitude, longitude, optional altitude), its
  distance and where it came from (a GPX file or drawn on the map).
- Courses are **reusable**: one course can be attached to several planned workouts and races. They live in a Courses list.
  (Recommended in the plan and taken as agreed with the go-ahead; open to change.)
- A planned workout and a race each have at most one course (`courseID`). The race-day planned workout shows the race's
  course when it has none of its own.
- Courses stay **out of iCloud** (as `mac-app.md` already decided): they are stored in the local-only store and go between
  Mac and iPhone over the direct link. The `courseID` on a planned workout or race is part of the synced record, so a device
  that hasn't got the course yet shows the workout without it until the next transfer.
- On the iPhone the Courses list is in More's **Training** section (More ▸ Courses), after Plans and Workout Library; Shoes moved to the General section. (Decided 2026-12-12; the tab is More now, not Athlete.)
- Heights for a course without them (a drawn course, a GPX file without `<ele>`) come from an **elevation model the Mac
  downloads** with the map blocks (open data such as Copernicus GLO-30) and sends along with them, so both devices look heights
  up offline and nothing about a course goes to a third party. (Recommended; open to change.)

## Parts

Each part is its own pull request.

1. **IOS-156 (TrainingKit): the course.** `Course` and `CoursePoint` in TrainingCore; a `CourseStore` (save, fetch one,
   list, delete) with a record of deleted courses so a delete reaches the other device; a SwiftData `CourseRecord` in the
   local-only store, an in-memory store for tests, `StoreSet.courseStore`; an optional `courseID` on `PlannedActivity` and
   `Race` (decoded leniently, so older records read as having none); `TrainingModel+Courses` to add, rename, replace the
   points, delete (which clears the links), attach and detach.
2. **IOS-157 (TrainingAppKit, shared):** GPX to `Course` (tracks first, then routes; segments joined; the name from the
   file, else the file name); the elevation profile against **distance** as well as time (grade fills, climbs and
   descents), with its card and detail screen; the course on a map (`RouteMapView`).
3. **IOS-158 (iPhone):** More ▸ Courses (add from Files, rename, delete); a Course row in the planned workout sheet and
   the race form (pick from the list or import); the Elevation and map cards in the Planned Workout view.
4. **IOS-159 (Mac):** Courses in the library panel (import, or drop a `.gpx` file on it; rename, delete); a Course row in
   the workout and race inspectors; elevation and map in the inspector of a planned workout. A copied plan keeps its
   course. MAC-108's "ask on a drag-copy whether to copy the route as the new plan's course" moved to IOS-164, as it makes
   a course of an activity's track.
5. **MAC-108 (TrainingAppKit link): sync.** Link version 5, so both apps must be updated together. Each check of the Mac
   compares the course lists both ways (id and last change, and the deleted ones); what one side lacks or has older is sent;
   a delete goes across; when both changed a course, the later change wins.
6. **IOS-160: maps for a course's area as soon as possible.** On the iPhone, adding or attaching a course puts the blocks it
   needs (`MapBlockNeeds`' rule: within 10 km, holes filled) on the wanted list at once (`WantedMapBlocks`) and checks the
   Mac straight away when it can reach it, instead of at the next opening; those blocks come first within the quiet 200 MB.
   On the Mac, courses count in `MapBlockNeeds`, and the blocks of the soonest planned workouts and races go to the front of
   the queue, ahead of the history; building starts when a course is added on the Mac or arrives from the iPhone. Until the
   map is there the workout shows the course with "Map not downloaded yet". The phone can't build maps itself (MVP4-102,
   MVP4-103), so without a paired Mac, or with the Mac closed, the map waits.

   **As built (2026-12-12):** on the iPhone every check with the Mac notes the blocks of all courses, those that just came
   from the Mac included (`WantedMapBlocks.note(courses:read:)`, a course read again only when it changed), so they are
   asked for first and fetched within the quiet limit; a course is somewhere the athlete means to run, attached or not.
   A course added, renamed or deleted here starts a check at once (`MacUploadViewModel.coursesChanged`, from
   `AppTabView`; the list the first load brings, and the one after courses came from the Mac, are only noted), and so does a course
   map that is opened (a plan's or race's card, the course screen) whose blocks weren't on the list yet
   (`ActivityRouteSource.courseMap`, `noteTiles`). On the Mac, `MacMapsModel` builds in this order: the blocks asked for
   (the iPhone's, or of a course or workout opened on the Mac); then the courses' blocks, of the soonest planned workout
   or race first (`MacStores.courseUses`, from today on), then of the courses not planned, the last changed first; then the
   history, newest first. Courses arriving from the iPhone start a build.
7. **IOS-161 (GeoMapKit): what drawing needs.** A tap or click on `MapView` gives its coordinate (iOS and macOS); a live
   overlay for a line that changes as it is edited (overlays are part of the cached image today); a public path router
   built from the matcher's `NetworkRouter`, so the line between two points follows paths and roads over longer distances
   than matching needs. Independent of parts 1 to 6.
8. **IOS-162 (iPhone and Mac): drawing a course.** "New Course" in the Map tab and in the Mac's Courses panel. Each tap or
   click adds a point and the line follows paths to it; a switch draws straight lines instead, for trails that aren't on
   the map. Drag a point to move it, delete a point, undo and redo; distance and climb shown while drawing. Save asks for a
   name and puts the course in the list. An imported course can be edited the same way. Following paths needs the area's
   map blocks; without them straight lines can still be drawn on the world overview.

   **As built (2026-12-12):** `CourseDrawing` holds the points put down and the legs between them (along the paths,
   straight, or as the edited course had it), one undo step per change; changes wait for each other's routing, so quick
   taps keep their order. `CoursePathFinder` reads the `LineNetwork` of the maps round the two points (a margin as wide as
   their distance, at least 1 km, read twice as wide and kept for the next legs) and asks `PathRouter`; it doesn't route
   legs over 25 km. **Changed from the plan:** a point is moved with two taps (select, then tap where it goes), not dragged,
   since GeoMapKit has no drag of a point yet (its question 72); the climb shows a dash until every point has a height,
   which drawn points get with IOS-163. An imported course keeps its source (`.gpx`) when changed; only a new one is
   `.drawn`. The Map tab's button starts where the map looks; the Courses list and the Mac's panel fit all the maps. **Not
   yet:** a VoiceOver user can't put a point on the map (GeoMapKit has no accessible way to pick a place, its question 72),
   so drawing needs sight; the bar's controls and the figures are labelled.
9. **IOS-163: heights.** The Mac downloads the elevation model for each map block it builds and sends it with the block;
   both apps fill in the heights of a course that has none.

   **As built (2026-12-12):** the model is the **Copernicus DEM GLO-30** (the athlete chose it over AWS Terrain Tiles,
   which was recommended as less work), read by GeoMapKit's new `Elevation` target (its question 73, GeoMapKit#162): the
   Mac downloads the squares of a degree a block touches and writes the block's `HeightGrid` (half metres at the model's
   one arc-second, deflated, about 1 to 2 MB) to Maps/Heights; the iPhone fetches the grids of its blocks over the link
   (version 6) without asking. Both apps fill in the points without a height of every course whose points all lie on
   grids that are here (`CourseHeights`): when a GPX file is added, when a drawing is saved, after grids arrive, and on the
   Mac after courses came from the iPhone; the change goes to the other device. A course is filled in whole or not at
   all; points with heights of their own keep them (a changed GPX course may then step where its drawn part joins). The
   drawing gives new points heights as they are put down (a straight leg one every 60 m), so the climb shows while
   drawing where the grids are. The credit the licence asks for is in More ▸ Map Data and under a drawn course's
   Elevation card. **Not done:** smoothing (the model is a surface model, so a path in a forest reads a few metres high),
   a course's points that lie outside the blocks built (its blocks are built first, so this is brief).
10. **IOS-164 (iPhone and Mac): a course from an activity's track.** "Save as Course" on an activity with a route (its
    detail screen on the iPhone, its inspector and context menu on the Mac): the route's points with the activity's heights,
    named after the activity, put in the Courses list; and "New Course from Activity…" in the Courses list, to pick one.
    The course is a copy, so editing it later leaves the activity alone. On the Mac a drag-copy of a done workout asks
    whether its route becomes the new plan's course (MAC-108's question, moved here from IOS-159). Needs the route on the device (on the iPhone from
    Health, on the Mac from what the iPhone sent).

    **As built (2026-12-12):** `CourseFromActivity` makes the course: the route's points, or a joined activity's parts' in
    order, with the activity's heights (its elevation samples, between which a height is on the line) where they reach and
    the GPS height elsewhere; source `.gpx` (a recorded line, no new `CourseSource` case, so TrainingKit is unchanged).
    "New Course from Activity…" lists the last year's activities with a route (`CoursesViewModel.routeChoices`). On the
    Mac, a copy of a done plan without a course asks (`routeCourseQuestion`); yes is one undoable change to the copy.
    See `trainingApp-design.md` and `mac-app.md`.

## Open

- Whether a course can be exported as GPX (for other apps or the Watch).
- The Watch: the course's map and elevation (WATCH-136, WATCH-150) once courses reach it.
