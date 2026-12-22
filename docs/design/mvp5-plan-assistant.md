# MVP5 — Plan Assistant: scoping

Status: draft for review. Covers TrainingKit (model, generator, guardrails) and TrainingApp (views, wizard, settings). Todo IDs are MVP5-1xx, tracked in the todo-rust MCP (Training ▸ MVP5: Plan Assistant).

## 1. What already exists

| Piece | Where | State |
|---|---|---|
| Macro / meso / micro | `TrainingCycle` + `CycleLevel` | Done. One type, three levels, parent links, children inside parents, siblings don't overlap. |
| Phase | `CyclePhase` (`base build peak taper race recovery transition`) | Done. Set on every cycle. |
| Micro length | `MesocycleTemplate.microLengthDays` | Done. The builder already lays out 10- and 14-day micros; `TrainingCycle` allows any length. |
| Layout backwards from a race | `CycleLayoutBuilder`, `MacroTemplate` | Done. |
| Guardrails | `PlanGuardrails` + `PlanEvaluator` (+ cycle-aware rules) | Done, but one global set, tuned for 7-day weeks. |
| Preferences | `PlanPreferences` | Designed (TrainingKit design §8.1), **not built**. Training days are a plain `Set<Weekday>`. |
| Goals | `Goal`, `GoalStore` | Model only; no UI, nothing reads them. |
| Week view | `MicroCycleView` / `MicroCycleViewModel` (renamed from `WeekView`/`WeekViewModel` in MVP5-108) | Hard-wired to 7 days (carousel, `chartRange` = −7…+13 days, `loadRange`, per-week caches keyed by `weekStart`). |

So the vocabulary the user asked for is mostly there. The new work is the **paradigm**, **availability**, the **generator**, and a **period-aware calendar view**.

## 1a. Decisions (design interview, 2026-10-12)

- **Phase is separate from the cycle hierarchy.** A phase consists of an integer number of mesocycles, for every paradigm. The micro/meso/macro structure is the calendar; the phase says what the block trains for.
- **Phase becomes paradigm-defined.** `CyclePhase` changes from a fixed enum to a named value (id + display name) so a paradigm, including new ones written in code, supplies its own phase names. No user-defined phases or paradigms in MVP5. Old stored enum values must keep decoding, and new fields are optional so the production CloudKit schema and older devices keep working.
- **Micros carry a phase and a load role.** The phase is what the block trains for; the role (`build`, `recovery`, `taper`, `race`) is how hard. A recovery micro keeps its phase. Guardrails that today read `phase == .recovery` or `.build` read the role instead.
- **Paradigm is chosen per plan.**
- **Conflicts:** when a preference conflicts with a guardrail the generator backs off and the preview lists each preference it overrode and why.
- **Running only.** Other sports remain manual planned workouts.
- **80/20 is measured by planned time in zone, per micro.**
- **Availability is stored per weekday** (the calendar revolves around weeks). **Preferred run types are stored per weekday too** (on `RunAvailability`, TrainingKit#117), several allowed per day.
- **Peak volume is asked per 7 days**; the generator scales it for other micro lengths.

## 2. Paradigm

A paradigm is plain `Codable` data, not a class hierarchy, so more can be added without new code paths:

```swift
struct TrainingParadigm: Sendable, Codable, Identifiable {
    var id: String                       // "polarized-80-20", "triphasic"
    var name: String
    var microLengthDays: Int             // 7, 10 or 14
    var mesoPattern: MesocycleTemplate   // build/recovery cadence, in micros
    var macroTemplate: (Race) -> MacroTemplate   // or a data form: phase blocks as fractions of the lead time
    var intensity: IntensityDistribution // target split over zone groups, per phase
    var hardSessions: HardSessionRules   // max per micro, min gap in days, allowed session types per phase
    var guardrailOverrides: PlanGuardrails.Overrides
    var extraRules: [ParadigmRule]       // rules only this paradigm needs
}
```

The generator asks the paradigm for the cycle layout (`microLengthDays`, `mesoPattern`, phase blocks) and for what each micro may contain. It never branches on a paradigm id.

### 80/20 (polarized)
- 7-day micros, 3:1 or 2:1 meso pattern.
- About 80% of training **time** in zones 1–2, about 20% in zones 4–5, little in zone 3. The app already computes this split (`PolarizedIntensitySplit`, the Time in Zone card, the 80th-percentile marker), so the check is a rule over data we have.
- Hard sessions: at most 2–3 per micro, never on consecutive days, a long easy run as the weekly anchor.

### Triphasic (Andrew Snow, *Run Elite*)
Phases, each made of whole mesocycles:
- **Conditioning** (optional, leading): for returning from illness or injury. Default 6 weeks, length set by the athlete. Easy runs only; starts at a percentage of the athlete's recent pre-break volume (default 50%, athlete-set) and ramps gently to 100% by the end of the phase, where base takes over.
- **Base**: any length, from the plan start to the start of structural. Slow easy running plus very short maximal sprints (about 8 s, e.g. hill sprints), which stay easy overall. Builds endurance.
- **Structural**: 6 weeks. Easy runs get faster (higher HR), sprint-type intervals get slower but longer.
- **Specific**: 6 weeks. Runs just slower than race pace, intervals just faster than race pace.
- **Taper** before the A race; days are set by the paradigm default and editable by the athlete.

Micro length is the athlete's choice: 7, 10 or 14 days. Structural and specific are fixed at **6 weeks (42 days)**: six 7-day micros or three 14-day micros. 42 isn't a multiple of 10, so with 10-day micros the phase is rounded to a whole number of micros (four, 40 days) and the preview says so.

Sessions per micro are **set by the athlete** (the wizard proposes a number from the available days and slots) and can exceed two hard sessions when there are many available days or two-a-days; the guardrails and the phase's session profile still limit what the planner accepts.

Short lead time: drop structural first; if still too short, shorten specific. Base is whatever is left, and the preview reports every compromise.

Race target for specific work comes from the race's goal pace, a target heart rate (needed for ultras and hilly courses), a perceived effort, or a prediction from fitness as the fallback.

### 80/20 (polarized)
- Phases: base, peak, taper (build kept as in today's `CyclePhase`; the paradigm lists what it uses). Default **7-day micros with a 2:1 meso pattern** (MAC-106); the athlete can choose 10 or 14 days, and 3:1 instead of 2:1.
- About 80% of planned **time** in zones 1–2 and about 20% in zones 4–5, little in zone 3, measured per micro. `PolarizedIntensitySplit`, the Time in Zone card and the 80th-percentile marker already compute this split, so the check is a rule over data we have.
- Hard sessions: capped per micro, never on consecutive days, one long easy run as the micro's anchor.

## 3. Guardrails: what's shared and what changes

**Shared by every paradigm** (the safety ceiling; load-based, so paradigm-neutral): CTL ramp, ATL/CTL ratio, TSB floor/ceiling (any day and race day), strain percentile, monotony, taper shape, minimum CTL gain per meso.

**Per paradigm** (`PlanGuardrails.Overrides` applied on top of the shared set): recovery cadence, recovery depth (`recoveryLoadFraction`), build step size, session-spacing limits.

**Removed and added:** the weekly-volume percentage cap (`maxBuildProgressionFraction`) is dropped (see 6.2) and a longest-run rule is added (no more than 10% over the longest run of the previous 4 weeks).

**New rules** a paradigm contributes: `intensityDistribution` (80/20 target share), `hardSessionSpacing`, `hardSessionsPerMicro`. These become new `PlanRule` cases so findings flow through the existing `PlanEvaluator`, the create-workout warnings and the Plan Assistant with no second warning system.

**Review: guardrails that assume a 7-day week** (to check and fix in TrainingKit before 10/14-day micros are trusted):
- `maxMicrosWithoutRecovery` counts micros, so 3 means 3 weeks at 7 days but 6 weeks at 14. Express it in days.
- `maxBuildProgressionFraction` is removed (see 6.2).
- `recoveryLoadFraction` compares total micro load, which is already length-neutral if both micros have the same length; it breaks when lengths differ. Compare per-day load.
- `maxMonotony` uses a trailing window; confirm its length is a constant, not tied to the micro.
- `maxCTLRampPerWeek` is already per 7 days; fine.
- Any rule using `Calendar` week boundaries instead of the cycle's own `dateRange` needs a check.

## 4. Availability

Availability follows the athlete's calendar, which revolves around weeks, so it is stored **per weekday**:

```swift
enum DaySlot: String, Sendable, Codable { case morning, afternoon, evening }
var runAvailability: [Weekday: Set<DaySlot>]   // absent or empty = no running that day
```

- Day selected, one part: one run, planned at that time of day. The number of runs per weekday is explicit (`RunAvailability.runs(on:)`, default 1, MVP5-131; set as a maximum with a segmented control under the parts, MVP5-132; the plan decides the actual number), capped at the free parts, so picking several parts does not imply several runs. Stored availability with the former combined `afternoonEvening` part reads as afternoon and evening. Guardrails and paradigm hard-session rules still apply (never two hard runs on one day).
- When the generator lays out a micro of any length, each micro day gets a date, and that date's weekday decides whether (and when) it can hold a run. In a 10-day micro the same micro day lands on different weekdays from one micro to the next, so the generator places sessions on whichever days are available and moves hard and rest days to fit.
- **Per-slot options (MVP5-127, MVP5-128).** Each available slot can also say whether a **long run is possible** (the athlete has the time) and whether a **track is available**. Like availability they are facts about the athlete's week, not about a plan, so they live on `RunAvailability`, optional with defaults (existing data decodes unchanged). The generator places long runs only on slots that allow them and track sessions only on track slots; with none it chooses another quality session instead of failing, since interval work never requires a track. The day screen of Running Availability offers only **Track available**, as one switch per day (MVP5-128; it sets the option on all three parts of the day, and the day counts as having a track when any selected part has one), with a footnote; there is no screen switch for long run possible, since the Long run type already says which days take a long run and the option stays at its default (on). The track option is stored but not read by the generator yet. Which run type goes on which micro day stays per plan (§4a).
- Availability does not depend on the paradigm, so changing paradigm never asks the athlete to re-pick it.
- Edited in Athlete settings and pre-filled in the Create Plan wizard, where it can be overridden for that plan only. The generator uses the slot for the planned start time and ordering within a day.

## 4a. Run type per day, peak volume, key races

**Run type per weekday.** The athlete can say which run types they want on which weekday, as part of Running Availability (TrainingKit#117):

```swift
enum RunType: String, Sendable, Codable, CaseIterable { case easy, recovery, threshold, interval, long }
var dayRunTypes: [Weekday: Set<RunType>]   // on RunAvailability; absent = the plan chooses
```

Like availability this is athlete-level and independent of the paradigm and micro length. A day can name **several** types; the generator picks one that suits the phase, the previous days and the paradigm's hard-session rules. Naming a type ties it to the days that name it (a long run named for Sunday goes only on Sunday); a type no day names is free and allowed on every running day, so the plan may put an easy run on a Sunday that names a long run. Several days can name one type (long on Saturday and Sunday). The generator maps weekdays onto micro days by date, so a 10-day micro needs no re-picking. In the app the types are rows on each weekday's screen in Running Availability.

`SessionType` from TrainingKit design §8.1 is not in the code yet; `RunType` is its first cut (tempo, hills etc. can be added later). It maps onto the existing `IntensityCategory`: recovery = `veryLow`, easy and long = `low`, threshold and interval = `high`. The generator fills a day from library workouts of that type (MVP5-5 picks by category) and falls back to the closest match. Preferences are soft: a paradigm's hard-session rules (spacing, count per micro) can override them, and the wizard says so when it does. With two slots on a day, the type applies to the main run; the second defaults to easy or recovery.

**Peak volume.** (`PlanPreferences.maxWeeklyVolume: [Sport: VolumeTarget]`, MVP5-133. The app's `PeakVolumeDraft` holds the typed value in meters, seconds or TRIMP; the generator plans by time or distance, so a peak in TRIMP is not used — see §9.) `maxWeeklyVolume: VolumeTarget` (distance or duration) is the ceiling the ramp climbs to and stops at, per 7 days so it means the same for 10- and 14-day micros (a 14-day micro may hold twice it). The ramp from `startingWeeklyVolume` is sized so the peak lands in the last build micro before the taper. If the guardrails stop the plan reaching it, the preview says so and shows the volume it did reach.

**Key races.** Plans link to races through `Race` and `RacePriority`:
- The macrocycle's `targetRaceID` is the **primary** race; the layout is built backwards from it (already how `CycleLayoutBuilder` works), so one plan has one primary race.
- **Secondary** races inside the plan get a mini-taper (a few easier days before) and a short recovery after, without breaking the build pattern; tertiary races are treated as training sessions, with no taper.
- A race's own meso (`targetRaceID` on a meso) is used when a plan has several key races in sequence.
- The wizard lists the athlete's upcoming races to choose from, with a "new race" shortcut, and shows which ones fall in the plan window.
- Race-day TSB and taper-shape guardrails apply per key race, as `PlanEvaluator` already does for loaded races.

## 5. Calendar view: Week → MicroCycle

Introduce a displayed-period abstraction instead of renaming first:

```swift
enum DisplayPeriod { case week(start: Date), micro(TrainingCycle) }   // dateRange + dayCount
```

Resolver: for the selected date, if a **micro-level cycle** contains it, show that micro (7, 10 or 14 days); otherwise show the calendar week. Paging steps to the previous/next period of whichever kind applies, so a plan boundary is crossed cleanly.

What has to stop assuming 7 days in `MicroCycleViewModel`: `displayedWeekStart`, `displayedWeekRange`, `chartRange(for:)` (−7…+13), `loadRange`, `activities(forWeekStarting:)`, and every cache keyed by `weekStart` (re-key by period start + length). The charts' window becomes "one period either side". The day-row timeline already renders one row per day, so it extends naturally.

Order of work: make the view model period-aware with no visible change (weeks only) → add micro resolution → rename `WeekView`/`WeekViewModel` to `MicroCycleView`/`MicroCycleViewModel` as its own mechanical PR, so the behavioural diff stays reviewable.

Header shows the cycle context: macro › meso › micro name and phase.

## 6. Planner

### 6.1 Pipeline

1. **Inputs:** paradigm, key races (primary anchors the plan), start date, availability (per weekday), preferred run types (per weekday), volume measure, starting volume, peak weekly volume, ramp, long-run cap, taper days, optional conditioning phase.
2. **Cycles:** the paradigm lays out phases as whole mesocycles, backwards from the primary race (`CycleLayoutBuilder`), and the cycles are held in memory, not saved.
3. **Volume curve:** one target per micro (6.2).
4. **Day assignment:** for each micro, each micro day gets a date; the date's weekday decides if it's available and in which slot; preferred run types (per weekday) pick what goes where (6.3).
5. **Workout selection and sizing:** each session gets a template chosen by content and sized to its share of the micro's target (6.4).
6. **Evaluate and adjust:** project load with the existing `DailyLoadSeries` / `FitnessMetricsCalculator`, run `PlanEvaluator` with the paradigm's guardrails, apply fixed adjustments, repeat up to N times (6.5).
7. **Preview:** proposal, remaining findings, every compromise (6.6). Nothing is saved until the athlete accepts.
8. **Commit:** cycles and `PlannedActivity` values (with `cycleID`) go in through `CycleStore` and `PlanStore`, the same data a hand-made plan uses.

### 6.2 Volume curve

- The measure is **TRIMP by default**, or distance or time, chosen per plan. The same measure is used for starting volume, peak and the ramp.
- Targets are set per micro from starting volume, the ramp, the peak (per 7 days, scaled by micro length), the micro's phase and its load role. Recovery micros step down, taper micros cut, the race micro is minimal.
- **Guardrail change:** the weekly-volume percentage cap (today `maxBuildProgressionFraction`, 10% load increase between build micros) goes away; it's not a useful rule. It is replaced by a **longest-run rule**: a long run may not exceed the longest run in the previous 4 weeks by more than 10%. The CTL ramp, ATL/CTL and TSB rules remain the load ceiling.
- If the guardrails stop the plan short of the peak, the preview shows the volume it reached.

### 6.3 Day assignment

- Hard days (`threshold`, `interval`) and the long run are placed first on available days that match the athlete's preferred run types for that weekday, then easy and recovery runs fill the rest.
- Each day's preferred run types are a set; the planner picks one that suits the phase and the paradigm's rules (spacing between hard sessions, hard sessions per micro).
- Two-a-days use the second slot for easy or recovery runs by default.
- An unavailable day gets no session. If a micro has too few available days for what the phase needs, the planner drops the least important session and reports it.

### 6.4 Workout selection and sizing

- The library is the only source: **the planner creates planned workouts from existing templates and never invents templates.**
- Templates carry no phase flag. The planner decides suitability from the template's content. A paradigm phase defines a *session profile* per run type; for now the profile is the **interval work-length range** (e.g. triphasic base: about 5–10 s sprints; structural: longer, slower intervals; specific: race-pace-relative intervals).
- A profile also gives an **intensity range as a fraction of the race target** (pace, HR or effort), e.g. specific-phase intervals at 100–105% of race pace. A step's target is resolved from the athlete's zones and settings when it has none of its own; a step that can't be resolved is ignored when matching.
- Selection is a hard filter (drop templates whose content violates the profile), then the closest fit; rotate among the best fits across micros for variety. Parameters (reps, length, distance) progress through the phase and step back on recovery micros.
- Sizing uses the existing planned-load estimator (`TRIMPPlanEstimator`) on the candidate, scaling parameters until the session meets its share of the micro's target; distance and time targets use the template's own totals.
- **Targets:** the planned workout keeps the template's structure, but the planner fills the pace/HR targets of its work steps from the phase's profile and the athlete's race target.
- **No match:** the day becomes an easy run, and the preview lists the gap ("no template with ~8 s sprints").

### 6.5 Adjust loop

Bounded: **N = 20 iterations** by default, a tunable constant. Each iteration takes the most severe remaining risk finding and applies the first adjustment that fits it, in this order, then re-evaluates:

| Finding | Adjustments, in order |
|---|---|
| CTL ramp, ATL/CTL, strain, monotony | scale down the offending micro's volume (to a floor); swap its hardest session for an easy run; deepen the following recovery micro |
| TSB too low (any day) | swap a hard session for easy; add rest day among the available days |
| Longest-run rule | shorten the long run to the limit |
| Recovery micro not recovering | reduce its volume to the recovery fraction |
| Too many micros without recovery | insert a recovery micro (shifts later micros; phases keep whole mesos) |
| Race-day TSB, taper shape | adjust taper volume |
| Paradigm rules (80/20 split, hard-session spacing or count) | swap sessions between hard and easy; move a hard session to an available day with enough gap |
| Flat plan (too little CTL gain per meso) | raise volume up to the peak, if the guardrails allow |

Anything unresolved after N iterations, or with no adjustment left, is reported in the preview, not hidden. The table and N are expected to change as tests show what works.

### 6.6 Re-planning

Mid-plan changes (injury, travel, missed weeks) regenerate **from today**: same paradigm, race and cycles, with current fitness as the new starting point. The past stays as it is, and the same preview and replace confirmation apply. Re-planning only a date range is not in MVP5.

### 6.7 Preview and commit

- Shows the cycle layout (phases, mesos, micros), the planned workouts, the projected CTL/ATL/TSB, the findings, and every compromise: preferences overridden, phases shortened, templates missing.
- **Replace:** committing replaces all planned workouts in the plan window from the start date on. The preview lists what will be removed (including manual planned workouts) first, and nothing is deleted before the athlete confirms. Completed activities and past days are never touched.
- Planned workouts are the same data as hand-made ones, so they appear in the calendar, sync to the Watch and can be edited afterwards.

## 7. Phasing

1. **Foundations (TrainingKit):** guardrail 7-day audit and fixes; `TrainingParadigm`; `PlanPreferences` with `runAvailability`; new paradigm rules.
2. **View:** period-aware view model, micro resolution, then the rename.
3. **Availability UI** in Athlete settings.
4. **Generator**, then the **wizard** (§9).
5. **Goal management UI**, standard plans.

Steps 1 and 2 are independent and can run in parallel.

## 8. Open questions
None blocking. Still to confirm from the book when encoding the triphasic phases (MVP5-100): the exact session profiles (interval work lengths and race-target fractions) per phase.

## 9. Create Plan wizard (MVP5-146)

The entry point for making a plan: a sheet from the Plans tab's **New Plan** action (`CreatePlanView`, driven by the tested `CreatePlanViewModel`; it replaces the old name prompt). Six steps with Back and Next in the bottom bar; Next is enabled only while the step is complete.

1. **Start date**: defaults to today, not in the past.
2. **Races** (MVP5-135): the athlete's upcoming races (read from the race store, two years ahead), each ticked or not, with the **window** shown per race: in the plan, before the start date, or after the target race (those two can't be ticked). The nearest primary race is ticked by default. A priority (primary, secondary, tertiary) can be chosen per race **for this plan only**; the stored race is never changed. Exactly one primary is required; the others are the generator's `otherRaces`. **Add a New Race…** opens the existing race sheet (which now asks for the distance, since TrainingKit's `Race` needs one) and ticks the new race.
3. **Training approach**: 80/20 polarized (default) or triphasic, the micro length 7, 10 or 14, and the meso-cycle pattern 2:1 (default) or 3:1 (MAC-106). Triphasic with a target that is not a marathon shows the calibration warning (MVP5-143, `TrainingParadigm.calibrationWarning(for:)`).
4. **Availability**: starts as the athlete's Running Availability (day parts, runs per day, run types, track) and is edited with the same day screens, **for this plan only**; nothing is written back, and a button restores the athlete's. A toggle offers the triphasic conditioning phase. Three more inputs follow the availability, all in the plan's `PlanPreferences` (so changing one hides a stale proposal):
   - **Keep this day free if possible** (MVP5-159): a switch in the day screen (`RunAvailability.preferablyFree`), so also in Athlete settings. The generator fills the other days first and uses this one only for a hard session or long run it cannot place otherwise, or when more runs a week are asked for than the other days hold. The weekday list says "Keep free".
   - **Runs per week** (MVP5-159): off by default (a run on every available day); a stepper from 1 up to the runs the availability allows, counting two runs in a day where the athlete allows them. A value above the current maximum reads as the maximum.
   - **Special blocks** (MVP5-161): 0 to 2, offered only for an approach with a specific phase (triphasic; 80/20 has none, so the stepper is hidden and 0 is sent). The copy says two sessions in one day, or back-to-back long runs for an ultra target. The review lists a compromise when fewer fit.

5. **Weekly volume** (MVP5-134, MVP5-162): two required fields in one measure, time or distance (TRIMP is not offered, as `PlanGenerator` does not plan by it). The **peak** (`PeakVolumeSection`) becomes `PlanPreferences.maxWeeklyVolume[.running]` and the generator's peak; there is no default. The **starting volume** (`StartingVolumeSection`) is what base starts from, pre-filled from the athlete's running of the last four weeks averaged to 7 days (3 hours when there is none; a distance is that time at the easy pace, zone 2) until the athlete types their own, and put back to the running when the peak's measure changes. The step is complete only when both are valid and the start is not above the peak.
6. **Review**: a name (default "<target race> plan"), the choices, **Generate Plan**, and then the preview of the proposal (MVP5-121): layout (dates, micro count, phases), planned workout count, compromises, risks and warnings, the calibration note, the projected fitness and form over the plan, the micro-cycles with their workouts (collapsible; one that isn't a build micro-cycle says its load, "Recovery" or "Taper", as the calendar's band does, MAC-106), and what activating would replace (see below).

**What it produces.** The wizard calls the generator and commits the plan with `TrainingModel.commit(_:named:activate:acceptingRisks:)`: **Create Draft** (the bottom bar) stores a draft and changes nothing in the calendar; **Activate Plan…** (below the preview) makes it the active plan. Activating asks first and says what it replaces, from `TrainingModel.preview`: the active plan's upcoming workouts that no activity completed stop counting (listed), and that plan is cancelled and kept as history if it has a completed workout, otherwise it becomes a draft; nothing is deleted. A plan with risks can always be a draft; to activate it the athlete ticks "I accept the risks above" (reset for every new proposal). If the preview could not be read, the review says so and activation is off, the draft still works. The comparison of a draft's form against the active plan's stays in the Plans tab (MVP5-125).

**What it builds the request from.** The macro is the paradigm's full-length one (`PlanMacro`): fixed phases (triphasic structural and specific 42 days, rounded to whole micros; polarized build 35 and peak 21 days, one taper micro, optional conditioning) with base taking what the lead time leaves; the generator's lead-time compromiser cuts it and the review lists the cuts. The meso is the chosen pattern with the chosen micro length; the generator splits each phase except the taper into one or more consecutive meso-cycles that end in recovery (a phase of a single micro-cycle is one build micro-cycle) (MAC-106), so a view must not assume one meso per phase. Plans stored before keep one meso per phase. The starting volume is the athlete's entry (step 5). With the conditioning phase on, `PlanRequest.currentVolume` is the last two weeks of running averaged to 7 days, passed only when it is below the starting volume, so conditioning builds up from what the athlete runs now to the starting volume of base (MVP5-160). Hard sessions per micro come from the paradigm's `maxHardSessionsPerMicro`, one long run per micro. Templates are the built-in library plus the athlete's unarchived templates. The planned workouts are named like the ones made by hand, with `WorkoutTemplate.defaultTitle` ("45min Easy Run", "23 km Long Run"), in the device's measurement system (`PlanRequest.distanceSystem`, `CreatePlanViewModel.distanceSystem`); plans made before keep their old names (APP-76). The review lists the generator's compromises, grouped per kind: sessions that found no place, workouts without a template, workouts with fewer recovery days around them than their template asks for (MVP5-147), micros whose volume could not reach the form aimed for (MVP5-151), and hard work not at the pace of its phase (MVP5-150). The marathon calibration note appears only for a race with no session profiles of its own: not for a 5k, 10k or half marathon (MVP5-154).

**Seam.** The generator is a closure, `PlanGenerating = (PlanRequest) async throws -> PlanProposal`, defaulting to `PlanGenerator.generate`, so an LLM-assisted generator can replace it without touching the wizard.

**Async rules.** The deciding state (the request and the inputs it came from) is read before the first `await`; a second Generate or Create tap while one runs is ignored; a proposal is shown only while the choices still equal those it was generated from (changing anything hides it); failures show inline on the review step; the sheet closes only when the draft is stored.

## Plans screen (MVP5-125)

Several plans exist side by side (TrainingKit MVP5-124) and only the active one feeds the calendar, the
micro-cycle view, the statistics and the Watch. The **Plans** tab lists them and
activates, archives, duplicates, renames and deletes them, and previews a draft's projected form against
the active plan's, which is the check before the plan assistant's commit step (MVP5-121) replaces the active
plan. Details: `trainingApp-design.md` §2.3.