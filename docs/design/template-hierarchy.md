# A hierarchy for the workout templates (MVP2-162)

**Status:** the levels agreed 2026-12-12 (the athlete's answers below); the details marked *proposed* still to confirm.

## Need

The Workout Library is one list per sport: about 25 running templates already, and more as the athlete adds their own.
Finding one, in the library or when planning a workout, means scrolling a long list.

## Decided (2026-12-12)

- **Levels: sport ▸ kind ▸ the athlete's own folders.** The kinds come from what a template already says, so every
  template, the athlete's own included, sorts itself; inside a kind the athlete can make folders where they want them.
  (Chosen over sport ▸ kind alone, which was recommended as less work, and over own folders alone.)
- **iPhone: drill down.** The Workout Library lists the sports' kinds; a kind opens its folders and templates on a screen
  of its own, a folder the same (like Files). Chosen over folding sections.
- **The pickers use the same levels** (planning a workout on the iPhone, the Mac's workout chooser); searching still gives
  one flat list of matches.

## Built (agreed 2026-12-12)

- **The kinds**, in this order, from the template's `purpose` and `sessionType`:
  Easy & Recovery (`easy`, `recovery`), Long Workouts (`long`; not "Long Runs", as cycling has them too), Tempo (`tempo`), Intervals (`interval`), Hills
  (`hillRepeats`), Tests (`maxHRTest`, `lthrTest`), Races (`race`), Other (no session type). A kind without templates
  isn't shown. A template moves to another kind by changing its session type, as the editor already allows.
- **Folders:** one level inside a kind (no folders in folders), stored as a name on the template: `WorkoutTemplate.folder:
  String?` in TrainingKit, so it syncs with the template as every other field does, and needs no store of its own. A
  folder exists while a template is in it; the last template out takes it away. In a kind, folders come first (by name),
  then the templates without one (by name).
- **Filing a template:** a Folder row in the template editor (iPhone and Mac): none, a folder already in that kind, or a
  new name. On the Mac also by dragging a template onto a folder in the library panel. Renaming a folder renames it on all
  its templates; there is no separate "delete folder" (move or delete its templates).
- **Mac:** the library panel's Workouts side becomes an outline: sport, kind and folder rows with disclosure triangles,
  remembered open or shut. The workout chooser the same.
- **The built-in templates** carry no folder; the athlete can file them like their own. Their folders are kept by the app
  on the device (`TemplateFolders`, as the watch screen links of the built-ins are): a built-in filed on the iPhone is not
  filed on the Mac. The athlete's own templates carry their folder and sync it.
- **Filing without the editor:** on the iPhone a template row's swipe or context menu has Move to Folder (a sheet: none, a
  folder of its kind, or a new one), and a folder row's has Rename; on the Mac a workout's context menu has Move to Folder.
  Dropping a workout on its kind's row takes it out of its folder. A workout dropped on another kind's row is refused.
- **Pickers:** the planned-workout sheet's Template row is a menu by sport ▸ kind ▸ folder (`TemplatePickerMenu`,
  `TemplateTree`); the Mac's workout chooser is the same outline as the panel. While searching, every kind and folder
  with a match is open.

## Build

1. **TrainingKit:** `WorkoutTemplate.folder` (Codable, absent in old data), the record field and migration, the sync of
   the field (iCloud and the Mac link), and `WorkoutKind` (the kinds and their order) with `WorkoutTemplate.kind`.
2. **App:** `WorkoutLibraryViewModel` gives sport ▸ kind ▸ folder ▸ templates; the iPhone library drills down, the Mac
   panel is an outline; the pickers use the same tree; the Folder row in the editor; drag onto a folder on the Mac.
