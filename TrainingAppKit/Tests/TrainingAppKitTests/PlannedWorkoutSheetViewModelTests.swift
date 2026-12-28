import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("PlannedWorkoutSheetViewModel")
struct PlannedWorkoutSheetViewModelTests {
    private func day(_ offset: Int) -> Date {
        Date(timeIntervalSince1970: 1_700_000_000 + Double(offset) * 86400)
    }

    private func makeModel() async -> (InMemoryStore, TrainingModel) {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store
        )
        let athlete = AthleteProfile.fixture(
            timeZoneIdentifier: "UTC", restingHeartRateBPM: 50, maxHeartRateBPM: 190
        )
        try? await store.save(athlete)
        return (store, TrainingModel(stores: stores, athlete: athlete))
    }

    @Test("selecting a template seeds parameter values and computes expectedLoad")
    func selectingTemplateSeedsDefaultsAndLoad() async {
        let (_, model) = await makeModel()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(0))

        viewModel.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun

        #expect(viewModel.parameterValues["duration"] == BuiltInWorkoutTemplates.recoveryRun.parameters[0].defaultValue)
        #expect(viewModel.workoutName == "20min Recovery Run")
        #expect(viewModel.expectedLoad != nil)
    }

    // MARK: Default title (MVP2-110)

    @Test("the default title follows the sliders until the athlete edits the name")
    func defaultTitleFollowsParameters() async {
        let (_, model) = await makeModel()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(0))
        viewModel.distanceSystem = .metric
        viewModel.selectedTemplate = BuiltInWorkoutTemplates.easyRun
        // 5 min warmup + 30 min + 5 min cooldown.
        #expect(viewModel.workoutName == "40min Easy Run")

        viewModel.setParameterValue(45 * 60, forKey: "duration")
        #expect(viewModel.workoutName == "55min Easy Run")

        viewModel.workoutName = "Morning jog"
        viewModel.setParameterValue(40 * 60, forKey: "duration")
        #expect(viewModel.workoutName == "Morning jog")
    }

    @Test("picking another template replaces a custom name with its title")
    func changingTemplateResetsCustomName() async {
        let (_, model) = await makeModel()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(0))
        viewModel.distanceSystem = .metric
        viewModel.selectedTemplate = BuiltInWorkoutTemplates.easyRun
        viewModel.workoutName = "Morning jog"

        viewModel.selectedTemplate = BuiltInWorkoutTemplates.longRun
        #expect(viewModel.workoutName == "20 km Long Run")

        viewModel.setParameterValue(23_000, forKey: "distance")
        #expect(viewModel.workoutName == "23 km Long Run")
    }

    @Test("typing the generated title back in doesn't count as customizing it")
    func retypingGeneratedTitleKeepsFollowing() async {
        let (_, model) = await makeModel()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(0))
        viewModel.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun

        viewModel.workoutName = "20min Recovery Run"
        viewModel.setParameterValue(30 * 60, forKey: "duration")

        #expect(viewModel.workoutName == "30min Recovery Run")
    }

    @Test("typing the name back to the generated title one character at a time resumes following")
    func typingBackToGeneratedTitleResumesFollowing() async {
        let (_, model) = await makeModel()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(0))
        viewModel.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun

        viewModel.workoutName = "20min Recovery Ru"
        viewModel.setParameterValue(25 * 60, forKey: "duration")
        #expect(viewModel.workoutName == "20min Recovery Ru")

        viewModel.workoutName = "25min Recovery Run"
        viewModel.setParameterValue(30 * 60, forKey: "duration")
        #expect(viewModel.workoutName == "30min Recovery Run")
    }

    @Test("the title's distances follow the distance system")
    func titleUsesDistanceSystem() async {
        let (_, model) = await makeModel()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(0))
        viewModel.distanceSystem = .metric
        viewModel.selectedTemplate = BuiltInWorkoutTemplates.longRun
        #expect(viewModel.workoutName == "20 km Long Run")

        viewModel.distanceSystem = .imperial
        #expect(viewModel.workoutName == "12.4 mi Long Run")
    }

    @Test("the generated title is saved as the workout's name")
    func savesGeneratedTitle() async {
        let (_, model) = await makeModel()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(0), scheduler: nil)
        viewModel.distanceSystem = .metric
        viewModel.selectedTemplate = BuiltInWorkoutTemplates.baseHillSprints
        viewModel.setParameterValue(10, forKey: "reps")

        let didSave = await viewModel.save(asOf: day(0))

        #expect(didSave)
        #expect(model.workouts.first?.name == "10x8sec Hill Sprints")
    }

    @Test("a cleared name saves as the generated title, not the bare template name")
    func clearedNameSavesGeneratedTitle() async {
        let (_, model) = await makeModel()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(0), scheduler: nil)
        viewModel.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun
        viewModel.workoutName = ""

        let didSave = await viewModel.save(asOf: day(0))

        #expect(didSave)
        #expect(model.workouts.first?.name == "20min Recovery Run")
    }

    // MARK: Editing the name (MVP2-110)

    @Test("edit mode starts with the saved name, editable")
    func editModeNameIsEditable() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, workout) = try await makeTemplatePlan(model: model, on: day(3))
        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: nil)

        #expect(viewModel.workoutName == workout.name)
    }

    @Test("renaming in edit mode saves a new workout and leaves a shared one alone")
    func renameCreatesNewWorkout() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, oldWorkout) = try await makeTemplatePlan(model: model, on: day(3))
        try await model.add(PlannedActivity(workoutID: oldWorkout.id, date: day(6)))
        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: nil)

        viewModel.workoutName = "Shakeout"
        #expect(await viewModel.save(asOf: day(0)))

        let saved = try #require(model.plans.first { $0.id == plan.id })
        #expect(saved.workoutID != oldWorkout.id)
        #expect(model.workouts.first { $0.id == saved.workoutID }?.name == "Shakeout")
        #expect(model.workouts.first { $0.id == oldWorkout.id }?.name == oldWorkout.name)
    }

    @Test("a rename schedules the new workout, which replaces the plan's Watch entry")
    func renameReschedules() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, oldWorkout) = try await makeTemplatePlan(model: model, on: day(3))
        let scheduler = FakeScheduler()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: scheduler)

        viewModel.workoutName = "Shakeout"
        #expect(await viewModel.save(asOf: day(0)))

        #expect(await scheduler.callLog == ["schedule"])
        #expect(!model.workouts.contains { $0.id == oldWorkout.id })
    }

    @Test("a failed reschedule after a rename leaves the plan and its workout untouched")
    func renameRescheduleFailureLeavesEverythingUntouched() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, oldWorkout) = try await makeTemplatePlan(model: model, on: day(3))
        let viewModel = PlannedWorkoutSheetViewModel(
            model: model, editing: plan, scheduler: FakeScheduler(scheduleShouldFail: true)
        )

        viewModel.workoutName = "Shakeout"
        #expect(!(await viewModel.save(asOf: day(0))))

        #expect(model.plans.first { $0.id == plan.id }?.workoutID == oldWorkout.id)
        #expect(model.workouts.map(\.id) == [oldWorkout.id])
    }

    @Test("renaming a workout that has no template keeps its steps")
    func renameWorkoutWithoutTemplate() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let workout = StructuredWorkout(
            name: "Hand-made", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1200), target: .heartRateZone(2))])]
        )
        let plan = PlannedActivity(workoutID: workout.id, date: day(3))
        try await model.add(workout)
        try await model.add(plan)
        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: nil)

        viewModel.workoutName = "Renamed"
        #expect(await viewModel.save(asOf: day(0)))

        let saved = try #require(model.plans.first { $0.id == plan.id })
        let renamed = try #require(model.workouts.first { $0.id == saved.workoutID })
        #expect(renamed.name == "Renamed")
        #expect(renamed.blocks == workout.blocks)
    }

    @Test("emptying the name in edit mode keeps the saved name")
    func emptyNameKeepsSavedName() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, oldWorkout) = try await makeTemplatePlan(model: model, on: day(3))
        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: nil)

        viewModel.workoutName = ""
        #expect(await viewModel.save(asOf: day(0)))

        #expect(model.plans.first?.workoutID == oldWorkout.id)
    }

    @Test("a still-default title follows a parameter change in edit mode; a custom name doesn't")
    func editModeTitleFollowsOnlyIfDefault() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, _) = try await makeTemplatePlan(model: model, on: day(3))
        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: nil)
        viewModel.distanceSystem = .metric
        // `makeTemplatePlan` names the workout "Recovery run", not the generated title.
        viewModel.setParameterValue(30 * 60, forKey: "duration")
        #expect(viewModel.workoutName == "Recovery run")

        var workout = try BuiltInWorkoutTemplates.recoveryRun.instantiate(
            name: "20min Recovery Run", values: ["duration": 20 * 60]
        )
        workout.workoutKitID = UUID()
        let defaultPlan = PlannedActivity(workoutID: workout.id, date: day(4))
        try await model.add(workout)
        try await model.add(defaultPlan)
        let followed = PlannedWorkoutSheetViewModel(model: model, editing: defaultPlan, scheduler: nil)
        followed.distanceSystem = .metric
        followed.setParameterValue(30 * 60, forKey: "duration")
        #expect(followed.workoutName == "30min Recovery Run")
    }

    @Test("setParameterValue(_:forKey:) recomputes expectedLoad, larger duration means more load")
    func settingParameterRecomputesLoad() async {
        let (_, model) = await makeModel()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(0))
        viewModel.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun
        let shortLoad = viewModel.expectedLoad?.value

        viewModel.setParameterValue(40 * 60, forKey: "duration")

        #expect(shortLoad != nil)
        #expect(viewModel.expectedLoad?.value ?? 0 > shortLoad ?? 0)
    }

    @Test("guardrail simulation never mutates the real stores")
    func guardrailSimulationDoesNotMutateRealStores() async {
        let (_, model) = await makeModel()
        try? await model.load(in: day(-7)...day(7))
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(0))

        viewModel.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun
        await viewModel.waitForGuardrailRecompute()

        #expect(model.plans.isEmpty)
        #expect(model.workouts.isEmpty)
    }

    @Test("guardrail findings for a history-thin athlete stay scoped to the window around date, not the whole ~1.5-year sandbox range")
    func guardrailFindingsAreScopedNearDate() async {
        let (_, model) = await makeModel()
        let plannedDate = day(400)
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: plannedDate)

        viewModel.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun
        await viewModel.waitForGuardrailRecompute()

        // A history-thin athlete's near-zero CTL/ATL can breach the ATL/CTL guardrail for hundreds
        // of consecutive days in the unscoped range -- this is the regression this test guards.
        #expect(viewModel.guardrailFindings.count <= 15)
        for finding in viewModel.guardrailFindings {
            #expect(finding.day >= plannedDate)
            #expect(finding.day <= plannedDate.addingTimeInterval(14 * 86400))
        }
        // Empty findings get a raw-numbers diagnostic instead of reading as silent "nothing to
        // flag" -- doesn't assert the exact text, just that one is present.
        #expect(viewModel.guardrailDiagnostic != nil)
    }

    @Test("the longest-run rule compares the planned run with the runs done before it, read from the store (MVP5-140)")
    func longestRunAgainstRecentRuns() async throws {
        let (store, model) = await makeModel()
        let plannedDate = day(400)
        // Four weeks of 40-minute runs before the planned day, none of them loaded into the model.
        let history = (1...20).map { offset in
            Activity(
                source: .manual, sport: .running, start: plannedDate.addingTimeInterval(Double(-offset) * 86400),
                duration: 2400, perceivedExertion: 4
            )
        }
        try await store.upsert(history)
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: plannedDate, scheduler: nil)

        viewModel.selectedTemplate = BuiltInWorkoutTemplates.longRun
        viewModel.setParameterValue(30_000, forKey: "distance")
        await viewModel.waitForGuardrailRecompute()

        #expect(viewModel.guardrailFindings.contains { $0.rule == .longestRun })

        // A run no longer than those before it is no jump: 30 minutes plus the easy run's warm-up and cool-down is 40.
        viewModel.selectedTemplate = BuiltInWorkoutTemplates.easyRun
        viewModel.setParameterValue(30 * 60, forKey: "duration")
        await viewModel.waitForGuardrailRecompute()
        #expect(!viewModel.guardrailFindings.contains { $0.rule == .longestRun })
    }

    @Test("a big addition on top of an established training history still produces a guardrail finding despite date carrying a non-midnight time-of-day")
    func largeAdditionStillProducesFindingsDespiteTimeOfDay() async {
        let (store, model) = await makeModel()
        // `day(_:)` itself is already not midnight-aligned (epoch 1_700_000_000 is 22:13:20 UTC) --
        // exactly the regression this guards: a finding on `plannedDate`'s own calendar day must
        // not be dropped just because `plannedDate` carries a later time-of-day than that day's
        // PlanFinding/FitnessMetrics entries (which are always midnight-aligned).
        let plannedDate = day(400)
        // 60 days of a modest, steady easy run: enough real history for CTL/ATL to clear the
        // ~42-day warmup and settle into an established (low, steady) trend by `plannedDate`, so
        // a 35km long run on top of it reads as a genuine ATL spike rather than the warmup-day
        // guard skipping everything.
        let history = (1...60).map { offset in
            Activity(
                source: .manual, sport: .running, start: plannedDate.addingTimeInterval(Double(-offset) * 86400),
                duration: 1800, perceivedExertion: 4
            )
        }
        try? await store.upsert(history)
        // `recomputeGuardrails()` seeds from `model.metrics`, which only reflects what `load(in:)`
        // last pulled from the store -- seeding the store alone (as above) doesn't populate it.
        try? await model.load(in: plannedDate.addingTimeInterval(-70 * 86400)...plannedDate)
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: plannedDate)

        viewModel.selectedTemplate = BuiltInWorkoutTemplates.longRun
        viewModel.setParameterValue(35_000, forKey: "distance")
        await viewModel.waitForGuardrailRecompute()

        #expect(!viewModel.guardrailFindings.isEmpty)
        // TSB is the direct freshness signal -- the days after the addition should read as a dip. They are rest days, so
        // low form there is a warning, not a risk (KIT-41).
        #expect(viewModel.guardrailFindings.contains { $0.rule == .tsbBand && $0.severity == .warning })
        // Always populated now (not just when there are no findings), so "what would tomorrow's
        // TSB/ratio be" is directly checkable from the sheet.
        #expect(viewModel.guardrailDiagnostic != nil)
        #expect(viewModel.guardrailDiagnostic?.contains("ratio=") == true)

        // The recovery from a single big addition spans several consecutive days per rule --
        // guardrailSummaries should collapse each rule's run(s) into far fewer rows than one per
        // day, though not necessarily exactly one per rule: a rule can dip out of band, briefly
        // recover, then dip again, which is genuinely two separate runs (contiguity is checked
        // precisely by the dedicated grouping test below).
        #expect(viewModel.guardrailSummaries.count < viewModel.guardrailFindings.count)
        let distinctRules = Set(viewModel.guardrailFindings.map(\.rule))
        #expect(Set(viewModel.guardrailSummaries.map(\.rule)) == distinctRules)
    }

    @Test("a race loaded on model.races fires PlanEvaluator's race-day TSB guardrail against this hypothetical addition")
    func raceDayTSBFindingFiresForALoadedRace() async {
        let (store, model) = await makeModel()
        let plannedDate = day(400)
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(identifier: "UTC")!
        // `FitnessMetrics`/`PlanFinding` days are always midnight-aligned; a race's own `date`
        // has to match that exactly for `PlanEvaluator`'s dictionary lookup to find it (see
        // `RaceSheetViewModel.save(asOf: day(0))`'s own doc comment) — `plannedDate` itself deliberately
        // isn't (epoch 1_700_000_000 is 22:13:20 UTC), so the race here is seeded pre-normalized
        // rather than at `plannedDate` directly.
        let raceDay = utcCalendar.startOfDay(for: plannedDate)
        let history = (1...60).map { offset in
            Activity(
                source: .manual, sport: .running, start: plannedDate.addingTimeInterval(Double(-offset) * 86400),
                duration: 1800, perceivedExertion: 4
            )
        }
        try? await store.upsert(history)
        // A race on the addition's own day -- the same big long run that dips TSB into
        // `tsbBand`'s risk band the day after also drives ATL up sharply the day of, which is
        // more than enough to breach `minTSBOnRaceDay` (5), a far stricter bound than
        // `minAcceptableTSB` (-30).
        try? await store.upsert([Race(name: "Race day", date: raceDay, priority: .primary)])
        try? await model.load(in: plannedDate.addingTimeInterval(-70 * 86400)...plannedDate)
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: plannedDate)

        viewModel.selectedTemplate = BuiltInWorkoutTemplates.longRun
        viewModel.setParameterValue(35_000, forKey: "distance")
        await viewModel.waitForGuardrailRecompute()

        #expect(viewModel.guardrailFindings.contains { $0.rule == .raceDayTSB && $0.day == raceDay })
    }

    @Test("guardrailSummaries collapses a contiguous run of the same rule into one entry with a day range")
    func guardrailSummariesCollapseContiguousRuns() async {
        let (_, model) = await makeModel()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(0))
        viewModel.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun

        // Synthesize three consecutive days of the same rule plus one separate day, bypassing the
        // real projection (already covered by other tests) to test the grouping logic in isolation.
        let findings = [
            PlanFinding(day: day(0), rule: .tsbBand, severity: .warning, value: 30, threshold: 25),
            PlanFinding(day: day(1), rule: .tsbBand, severity: .risk, value: -40, threshold: -30),
            PlanFinding(day: day(2), rule: .tsbBand, severity: .warning, value: 28, threshold: 25),
            PlanFinding(day: day(5), rule: .monotony, severity: .risk, value: 2.4, threshold: 2.0),
        ]
        viewModel.setGuardrailFindingsForTesting(findings)

        let summaries = viewModel.guardrailSummaries
        #expect(summaries.count == 2)
        let tsbSummary = summaries.first { $0.rule == .tsbBand }
        #expect(tsbSummary?.dayCount == 3)
        #expect(tsbSummary?.firstDay == day(0))
        #expect(tsbSummary?.lastDay == day(2))
        // Worst severity across the run, not the first/last day's own.
        #expect(tsbSummary?.severity == .risk)
        let monotonySummary = summaries.first { $0.rule == .monotony }
        #expect(monotonySummary?.dayCount == 1)
        // Sorted worst-severity first; both runs here are .risk, so earliest day breaks the tie.
        #expect(summaries.first?.rule == .tsbBand)
    }

    @Test("save() persists a library workout and a matching planned activity")
    func saveAddsWorkoutAndPlan() async {
        let (_, model) = await makeModel()
        // `scheduler: nil` -- the real WorkoutKitBridge's `schedule` requires a genuine app bundle
        // context and crashes when called from this test executable.
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(2), scheduler: nil)
        viewModel.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun

        let didSave = await viewModel.save(asOf: day(0))

        #expect(didSave)
        #expect(model.workouts.count == 1)
        #expect(model.plans.count == 1)
        #expect(model.plans.first?.workoutID == model.workouts.first?.id)
        #expect(viewModel.saveError == nil)
    }

    @Test("save() fails without a selected template")
    func saveFailsWithoutTemplate() async {
        let (_, model) = await makeModel()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(0), scheduler: nil)

        let didSave = await viewModel.save(asOf: day(0))

        #expect(!didSave)
        #expect(model.workouts.isEmpty)
    }

    @Test("save() schedules a plan due within the next 7 days")
    func saveSchedulesPlanInWindow() async {
        let (_, model) = await makeModel()
        let scheduler = FakeScheduler()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(6), scheduler: scheduler)
        viewModel.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun

        let didSave = await viewModel.save(asOf: day(0))

        #expect(didSave)
        #expect(await scheduler.scheduledPlans.map(\.id) == model.plans.map(\.id))
    }

    @Test("a successful save reports a plan change, so the Watch sync runs again; a failed one doesn't")
    func saveReportsPlanChange() async {
        let (_, model) = await makeModel()
        let changes = ChangeCounter()
        let failing = PlannedWorkoutSheetViewModel(
            model: model, date: day(1), scheduler: FakeScheduler(scheduleShouldFail: true)
        )
        failing.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun
        failing.onPlansChanged = { changes.count += 1 }
        #expect(!(await failing.save(asOf: day(0))))
        #expect(changes.count == 0)

        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(1), scheduler: FakeScheduler())
        viewModel.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun
        viewModel.onPlansChanged = { changes.count += 1 }
        #expect(await viewModel.save(asOf: day(0)))
        #expect(changes.count == 1)
    }

    @Test("save() leaves a plan beyond the next 7 days for WatchScheduleSync to schedule later")
    func saveSkipsPlanBeyondWindow() async {
        let (_, model) = await makeModel()
        let scheduler = FakeScheduler()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(7), scheduler: scheduler)
        viewModel.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun

        let didSave = await viewModel.save(asOf: day(0))

        #expect(didSave)
        #expect(model.plans.count == 1)
        #expect(await scheduler.callLog.isEmpty)
    }

    @Test("save() refuses a workout that can't go on the Watch, and the error says why (MVP2-119)")
    func saveReportsWatchIncompatibility() async {
        let (_, model) = await makeModel()
        let scheduler = FakeScheduler(validateShouldFail: true)
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(1), scheduler: scheduler)
        viewModel.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun

        let didSave = await viewModel.save(asOf: day(0))

        #expect(!didSave)
        #expect(viewModel.saveError?.contains(FakeScheduler.unsupportedReason) == true)
        #expect(model.workouts.isEmpty)
        #expect(model.plans.isEmpty)
    }

    @Test("save() persists nothing when schedule() fails, rather than leaving an orphaned library workout")
    func saveLeavesNoOrphanWhenScheduleFails() async {
        let (_, model) = await makeModel()
        let scheduler = FakeScheduler(scheduleShouldFail: true)
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(1), scheduler: scheduler)
        viewModel.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun

        let didSave = await viewModel.save(asOf: day(0))

        #expect(!didSave)
        #expect(viewModel.saveError != nil)
        // sync() succeeded (that's what schedule() draws its CustomWorkout mapping from too), but
        // schedule() failing must not leave the workout it already validated sitting in the
        // library with nothing referencing it.
        #expect(model.workouts.isEmpty)
        #expect(model.plans.isEmpty)
    }

    @Test("a second concurrent save() call is a no-op while the first is still in flight")
    func concurrentSaveCallsDoNotDoubleSave() async {
        let (_, model) = await makeModel()
        let scheduler = FakeScheduler()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(1), scheduler: scheduler)
        viewModel.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun

        let now = day(0)
        async let first = viewModel.save(asOf: now)
        async let second = viewModel.save(asOf: now)
        let (firstResult, secondResult) = await (first, second)

        // Exactly one of the two actually saved -- both racing to `true` (or both silently
        // dropping to `false`) would either double-persist or silently lose the save.
        #expect(firstResult != secondResult)
        #expect(model.workouts.count == 1)
        #expect(model.plans.count == 1)
    }

    // MARK: - Edit mode (MVP2-39)

    /// A plan scheduling a small library workout, loaded into `model`.
    private func makeEditablePlan(
        model: TrainingModel, on date: Date, override: Double? = nil
    ) async throws -> (PlannedActivity, StructuredWorkout) {
        let workout = StructuredWorkout(
            name: "Steady", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1800), target: .heartRateZone(2))])]
        )
        let plan = PlannedActivity(workoutID: workout.id, date: date, expectedLoadOverride: override)
        try await model.add(workout)
        try await model.add(plan)
        return (plan, workout)
    }

    @Test("editing seeds date, override and expected load from the plan, and exposes the workout read-only")
    func editingSeedsFromPlan() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, _) = try await makeEditablePlan(model: model, on: day(3), override: 77)

        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: nil)

        #expect(viewModel.isEditing)
        #expect(viewModel.date == day(3))
        #expect(viewModel.loadOverride == 77)
        #expect(viewModel.editedWorkoutName == "Steady")
        #expect(viewModel.expectedLoad?.value == 77)
        #expect(viewModel.guardrailDiagnostic != nil)
    }

    @Test("editing seeds the plan's notes, saves a change trimmed, and schedules nothing for it (KIT-37)")
    func editingNotes() async throws {
        let (store, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, _) = try await makeEditablePlan(model: model, on: day(3))
        try await model.setNotes("Strides", forPlan: plan.id)
        let scheduler = FakeScheduler()
        let viewModel = PlannedWorkoutSheetViewModel(
            model: model, editing: try #require(model.plans.first { $0.id == plan.id }), scheduler: scheduler)
        #expect(viewModel.notes == "Strides")
        #expect(!viewModel.hasUnsavedChanges)

        viewModel.notes = "Drive up first\n"
        #expect(viewModel.hasUnsavedChanges)
        #expect(await viewModel.save(asOf: day(0)))
        #expect(try await store.plan(id: plan.id)?.notes == "Drive up first")
        #expect(!viewModel.hasUnsavedChanges)
        #expect(await scheduler.callLog.isEmpty)

        viewModel.notes = "  "
        #expect(await viewModel.save(asOf: day(0)))
        #expect(try await store.plan(id: plan.id)?.notes == nil)
    }

    @Test("editing's loadOverride replaces the estimate in expectedLoad and clearing it restores the estimate")
    func editingOverrideReplacesEstimate() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, _) = try await makeEditablePlan(model: model, on: day(3))
        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: nil)
        let estimate = try #require(viewModel.expectedLoad?.value)
        #expect(viewModel.isExpectedLoadEstimated)

        viewModel.loadOverride = estimate + 100
        #expect(viewModel.expectedLoad?.value == estimate + 100)
        // The athlete's own figure is a target, not an estimate (MVP2-8).
        #expect(!viewModel.isExpectedLoadEstimated)

        viewModel.loadOverride = nil
        #expect(viewModel.expectedLoad?.value == estimate)
        #expect(viewModel.isExpectedLoadEstimated)
    }

    @Test("saving an edit that changes only the override updates the plan in place and never touches WorkoutKit")
    func editOverrideOnlyDoesNotReschedule() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, _) = try await makeEditablePlan(model: model, on: day(3))
        let scheduler = FakeScheduler()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: scheduler)

        viewModel.loadOverride = 42
        let didSave = await viewModel.save(asOf: day(0))

        #expect(didSave)
        #expect(model.plans.count == 1)
        #expect(model.plans.first?.id == plan.id)
        #expect(model.plans.first?.expectedLoadOverride == 42)
        #expect(model.plans.first?.date == day(3))
        #expect(await scheduler.callLog.isEmpty)
    }

    @Test("saving an edit that moves the day schedules the new day, which replaces the old entry")
    func editMovingDayReschedules() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, _) = try await makeEditablePlan(model: model, on: day(3))
        let scheduler = FakeScheduler()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: scheduler)

        viewModel.date = day(5)
        let didSave = await viewModel.save(asOf: day(0))

        #expect(didSave)
        #expect(model.plans.count == 1)
        #expect(model.plans.first?.date == day(5))
        #expect(await scheduler.callLog == ["schedule"])
        #expect(await scheduler.scheduledPlans.first?.date == day(5))
    }

    @Test("a failed reschedule leaves the plan on its old day and reports the error")
    func editRescheduleFailureLeavesPlanUntouched() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, _) = try await makeEditablePlan(model: model, on: day(3))
        let scheduler = FakeScheduler(scheduleShouldFail: true)
        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: scheduler)

        viewModel.date = day(5)
        let didSave = await viewModel.save(asOf: day(0))

        #expect(!didSave)
        #expect(viewModel.saveError != nil)
        #expect(model.plans.first?.date == day(3))
        #expect(await scheduler.unscheduledPlans.isEmpty)
    }

    @Test("moving a plan beyond the next 7 days removes its Watch entry instead of scheduling it")
    func editMovingBeyondWindowUnschedules() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, _) = try await makeEditablePlan(model: model, on: day(3))
        let scheduler = FakeScheduler()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: scheduler)

        viewModel.date = day(10)
        #expect(await viewModel.save(asOf: day(0)))

        #expect(model.plans.first?.date == day(10))
        #expect(await scheduler.callLog == ["unschedule"])
        #expect(await scheduler.unscheduledPlans.map(\.id) == [plan.id])
    }

    @Test("editing a plan whose workout left the library still saves, without a name or any WorkoutKit call")
    func editOrphanedPlan() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let orphan = PlannedActivity(workoutID: UUID(), date: day(3))
        try await model.add(orphan)
        let scheduler = FakeScheduler()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: orphan, scheduler: scheduler)

        #expect(viewModel.editedWorkoutName == nil)
        viewModel.date = day(5)
        #expect(await viewModel.save(asOf: day(0)))

        #expect(model.plans.first?.date == day(5))
        #expect(await scheduler.callLog.isEmpty)
    }

    @Test("minimumDate in edit mode reaches back to a past plan's own day, never before it")
    func editMinimumDateIncludesPastPlanDay() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, _) = try await makeEditablePlan(model: model, on: day(1))
        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: nil)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = model.athlete.timeZone

        #expect(viewModel.minimumDate(asOf: day(5)) == calendar.startOfDay(for: day(1)))
        // A future plan keeps the normal "today" bound.
        let (future, _) = try await makeEditablePlan(model: model, on: day(9))
        let futureViewModel = PlannedWorkoutSheetViewModel(model: model, editing: future, scheduler: nil)
        #expect(futureViewModel.minimumDate(asOf: day(5)) == calendar.startOfDay(for: day(5)))
    }

    // MARK: - Editing parameters (MVP2-41)

    /// A plan scheduling a workout instantiated from the built-in recovery-run template, so it carries
    /// its template id and parameter values.
    private func makeTemplatePlan(
        model: TrainingModel, on date: Date, duration: Double = 20 * 60
    ) async throws -> (PlannedActivity, StructuredWorkout) {
        var workout = try BuiltInWorkoutTemplates.recoveryRun.instantiate(values: ["duration": duration])
        workout.workoutKitID = UUID()
        let plan = PlannedActivity(workoutID: workout.id, date: date)
        try await model.add(workout)
        try await model.add(plan)
        return (plan, workout)
    }

    // MARK: Picking from the ranked list (MVP5-156)

    /// A ranked workout from `template` with `values` over its defaults.
    private func ranked(_ template: WorkoutTemplate, _ values: [String: Double] = [:]) throws -> RankedWorkout {
        var all = Dictionary(uniqueKeysWithValues: template.parameters.map { ($0.key, $0.defaultValue) })
        all.merge(values) { _, new in new }
        let workout = try template.instantiate(name: template.name, venue: nil, values: all)
        return RankedWorkout(
            template: template, values: all, workout: workout, seconds: 1_800, load: 30, endOfMicroTSB: nil, microSeconds: nil, reasons: []
        )
    }

    @Test("picking a ranked workout when creating selects its template and sets its parameters")
    func choosingWhenCreating() async throws {
        let (_, model) = await makeModel()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(1), scheduler: nil)
        viewModel.distanceSystem = .metric

        viewModel.choose(try ranked(BuiltInWorkoutTemplates.easyRun, ["duration": 45 * 60]))

        #expect(viewModel.selectedTemplate?.id == BuiltInWorkoutTemplates.easyRun.id)
        #expect(viewModel.parameterValues["duration"] == 2_700.0)
        #expect(viewModel.workoutName == "55min Easy Run")
        #expect(viewModel.canSave)
        #expect(await viewModel.save(asOf: day(0)))
        #expect(model.workouts.first?.templateID == BuiltInWorkoutTemplates.easyRun.id)
    }

    @Test("a ranked workout's values are kept as ranked, also between the slider's notches")
    func choosingKeepsRankedValues() async throws {
        let (_, model) = await makeModel()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(1), scheduler: nil)
        let duration = try #require(BuiltInWorkoutTemplates.easyRun.parameters.first { $0.key == "duration" })
        let between = duration.sliderRange.lowerBound + 100

        viewModel.choose(try ranked(BuiltInWorkoutTemplates.easyRun, ["duration": between]))

        #expect(viewModel.parameterValues["duration"] == between)
        #expect(duration.snapped(between, kind: BuiltInWorkoutTemplates.easyRun.kind) != between)
    }

    @Test("picking a ranked workout when editing replaces the plan's workout in place and drops its load override")
    func choosingWhenEditing() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, oldWorkout) = try await makeTemplatePlan(model: model, on: day(3))
        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: nil)
        viewModel.loadOverride = 99
        #expect(viewModel.canReplaceWorkout)

        viewModel.choose(try ranked(BuiltInWorkoutTemplates.easyRun, ["duration": 45 * 60]))

        #expect(viewModel.loadOverride == nil)
        #expect(viewModel.editableParameters.map(\.key) == BuiltInWorkoutTemplates.easyRun.parameters.map(\.key))
        #expect(viewModel.parameterValues["duration"] == 2_700.0)
        #expect(await viewModel.save(asOf: day(0)))

        let saved = try #require(model.plans.first { $0.id == plan.id })
        #expect(saved.workoutID != oldWorkout.id)
        #expect(saved.date == plan.date)
        #expect(saved.expectedLoadOverride == nil)
        let workout = try #require(model.workouts.first { $0.id == saved.workoutID })
        #expect(workout.templateID == BuiltInWorkoutTemplates.easyRun.id)
        #expect(workout.parameterValues?["duration"] == 2_700.0)
        #expect(!model.workouts.contains { $0.id == oldWorkout.id })   // nothing else used the old workout
    }

    @Test("replacing keeps a workout that other plans share, and a failed schedule leaves the plan untouched")
    func choosingKeepsSharedWorkoutAndSurvivesFailure() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, oldWorkout) = try await makeTemplatePlan(model: model, on: day(3))
        try await model.add(PlannedActivity(workoutID: oldWorkout.id, date: day(6)))
        let failing = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: FakeScheduler(scheduleShouldFail: true))
        failing.choose(try ranked(BuiltInWorkoutTemplates.longRun))
        #expect(!(await failing.save(asOf: day(0))))
        #expect(model.plans.first { $0.id == plan.id }?.workoutID == oldWorkout.id)

        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: nil)
        viewModel.choose(try ranked(BuiltInWorkoutTemplates.longRun))
        #expect(await viewModel.save(asOf: day(0)))

        #expect(model.workouts.contains { $0.id == oldWorkout.id })
        #expect(model.plans.first { $0.id == plan.id }?.workoutID != oldWorkout.id)
    }

    @Test("a plan whose workout is gone can't be replaced from the list, and the list is made for the sheet's day and plan")
    func replaceAvailabilityAndSuggestions() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let creating = PlannedWorkoutSheetViewModel(model: model, date: day(2), scheduler: nil)
        #expect(!creating.canReplaceWorkout)
        #expect(creating.makeSuggestions().day == day(2))
        #expect(creating.makeSuggestions().replacing == nil)

        let orphan = PlannedActivity(workoutID: UUID(), date: day(3))
        try await model.add(orphan)
        let editing = PlannedWorkoutSheetViewModel(model: model, editing: orphan, scheduler: nil)
        #expect(!editing.canReplaceWorkout)
        editing.choose(try ranked(BuiltInWorkoutTemplates.easyRun))   // ignored
        #expect(editing.parameterValues.isEmpty)

        let (plan, _) = try await makeTemplatePlan(model: model, on: day(4))
        #expect(PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: nil).makeSuggestions().replacing?.id == plan.id)
    }

    @Test("canSave: a new plan needs a template, an edit can always save (regression: edit mode's save button was disabled)")
    func canSaveInEditAndCreate() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let creating = PlannedWorkoutSheetViewModel(model: model, date: day(1), scheduler: nil)
        #expect(!creating.canSave)
        creating.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun
        #expect(creating.canSave)

        let (plan, _) = try await makeTemplatePlan(model: model, on: day(3))
        #expect(PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: nil).canSave)
    }

    @Test("editing a template-built plan seeds the recorded parameter values and offers its parameters")
    func editingSeedsParameters() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, _) = try await makeTemplatePlan(model: model, on: day(3), duration: 35 * 60)

        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: nil)

        #expect(viewModel.canEditParameters)
        #expect(viewModel.editableParameters.map(\.key) == BuiltInWorkoutTemplates.recoveryRun.parameters.map(\.key))
        #expect(viewModel.parameterValues["duration"] == 35.0 * 60)
    }

    @Test("a workout without a recorded template can't have its parameters edited")
    func editingLegacyWorkoutHasNoParameters() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let workout = StructuredWorkout(
            name: "Old", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1800), target: .heartRateZone(2))])]
        )
        let plan = PlannedActivity(workoutID: workout.id, date: day(3))
        try await model.add(workout)
        try await model.add(plan)

        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: nil)

        #expect(!viewModel.canEditParameters)
        #expect(viewModel.editableParameters.isEmpty)
    }

    @Test("changing a parameter in edit mode updates the expected load")
    func editingParameterUpdatesLoad() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, _) = try await makeTemplatePlan(model: model, on: day(3), duration: 20 * 60)
        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: nil)
        let before = try #require(viewModel.expectedLoad?.value)

        viewModel.setParameterValue(60 * 60, forKey: "duration")

        #expect((viewModel.expectedLoad?.value ?? 0) > before)
    }

    @Test("saving a parameter change gives the plan a new workout, reschedules it, and removes the unshared old one")
    func saveParameterChangeReplacesWorkout() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, oldWorkout) = try await makeTemplatePlan(model: model, on: day(3), duration: 20 * 60)
        let scheduler = FakeScheduler()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: scheduler)

        viewModel.setParameterValue(45 * 60, forKey: "duration")
        let didSave = await viewModel.save(asOf: day(0))

        #expect(didSave)
        let saved = try #require(model.plans.first { $0.id == plan.id })
        #expect(saved.workoutID != oldWorkout.id)
        let newWorkout = try #require(model.workouts.first { $0.id == saved.workoutID })
        #expect(newWorkout.name == oldWorkout.name)
        #expect(newWorkout.templateID == oldWorkout.templateID)
        #expect(newWorkout.parameterValues?["duration"] == 45.0 * 60)
        #expect(!model.workouts.contains { $0.id == oldWorkout.id })
        #expect(await scheduler.callLog == ["schedule"])
    }

    @Test("saving a parameter change keeps the old workout when another plan still uses it")
    func saveParameterChangeKeepsSharedWorkout() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, oldWorkout) = try await makeTemplatePlan(model: model, on: day(3))
        try await model.add(PlannedActivity(workoutID: oldWorkout.id, date: day(6)))
        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: nil)

        viewModel.setParameterValue(45 * 60, forKey: "duration")
        #expect(await viewModel.save(asOf: day(0)))

        #expect(model.workouts.contains { $0.id == oldWorkout.id })
        #expect(model.plans.filter { $0.workoutID == oldWorkout.id }.count == 1)
    }

    @Test("saving without touching a parameter leaves the plan on its existing workout")
    func saveWithoutParameterChangeKeepsWorkout() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, oldWorkout) = try await makeTemplatePlan(model: model, on: day(3))
        let scheduler = FakeScheduler()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: scheduler)

        viewModel.loadOverride = 33
        #expect(await viewModel.save(asOf: day(0)))

        #expect(model.plans.first?.workoutID == oldWorkout.id)
        #expect(model.workouts.count == 1)
        #expect(await scheduler.callLog.isEmpty)
    }

    @Test("a failed reschedule after a parameter change leaves the plan and its workout untouched")
    func parameterChangeRescheduleFailureLeavesEverythingUntouched() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let (plan, oldWorkout) = try await makeTemplatePlan(model: model, on: day(3))
        let scheduler = FakeScheduler(scheduleShouldFail: true)
        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: scheduler)

        viewModel.setParameterValue(45 * 60, forKey: "duration")
        #expect(!(await viewModel.save(asOf: day(0))))

        #expect(model.plans.first?.workoutID == oldWorkout.id)
        #expect(model.workouts.map(\.id) == [oldWorkout.id])
    }

    @Test("minimumDate(asOf:) is the given day's calendar start in the athlete's timezone")
    func minimumDateIsStartOfGivenDayInAthleteTimeZone() async {
        let (_, model) = await makeModel()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(0))

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = model.athlete.timeZone
        // Pinned to day(5) rather than .now -- matches MicroCycleViewModel.isPast(_:asOf:)'s own
        // injectable-`today` convention, so this doesn't race a real midnight boundary.
        #expect(viewModel.minimumDate(asOf: day(5)) == calendar.startOfDay(for: day(5)))
    }

    // MARK: Venue (MVP2-151)

    @Test("selecting a template that leaves the venue open preselects the athlete's usual venue")
    func selectingTemplatePreselectsAthleteVenue() async {
        let (_, model) = await makeModel()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(0))

        viewModel.selectedTemplate = BuiltInWorkoutTemplates.easyRun
        #expect(viewModel.offersVenueChoice)
        #expect(viewModel.venue == BuiltInWorkoutTemplates.easyRun.defaultVenue(for: model.athlete))

        viewModel.venue = .indoor(.treadmill)
        viewModel.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun
        #expect(viewModel.venue == BuiltInWorkoutTemplates.recoveryRun.defaultVenue(for: model.athlete))
    }

    @Test("a template that fixes the venue locks the picker")
    func fixedVenueLocksPicker() async {
        let (_, model) = await makeModel()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(0))

        viewModel.selectedTemplate = BuiltInWorkoutTemplates.shortIntervalRunTrack

        #expect(!viewModel.offersVenueChoice)
        #expect(viewModel.venue == .outdoor(.track))
    }

    @Test("the chosen venue is saved on the workout")
    func chosenVenueIsSaved() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(3), scheduler: nil)
        viewModel.selectedTemplate = BuiltInWorkoutTemplates.easyRun
        viewModel.venue = .indoor(.treadmill)

        #expect(await viewModel.save(asOf: day(0)))

        #expect(model.workouts.last?.venue == .indoor(.treadmill))
    }

    @Test("changing the venue when editing saves a new workout with it")
    func editingVenueReplacesWorkout() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let creating = PlannedWorkoutSheetViewModel(model: model, date: day(3), scheduler: nil)
        creating.selectedTemplate = BuiltInWorkoutTemplates.easyRun
        creating.venue = .outdoor(.road)
        #expect(await creating.save(asOf: day(0)))
        let plan = try #require(model.plans.last)

        let editing = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: nil)
        #expect(editing.venue == .outdoor(.road))
        editing.venue = .indoor(.treadmill)
        #expect(await editing.save(asOf: day(0)))

        let saved = try #require(model.plans.first { $0.id == plan.id })
        #expect(model.workouts.first { $0.id == saved.workoutID }?.venue == .indoor(.treadmill))
    }

    @Test("the sport is the template's, and the venue choices follow from it")
    func sportComesFromTemplate() async {
        let (_, model) = await makeModel()
        let viewModel = PlannedWorkoutSheetViewModel(model: model, date: day(3), scheduler: nil)
        #expect(viewModel.sport == nil)

        viewModel.selectedTemplate = BuiltInWorkoutTemplates.easyRun

        #expect(viewModel.sport == .running)
        #expect(viewModel.venueChoices == Venue.choices(for: .running))
    }

    @Test("the venue options include a venue the template doesn't list, so the picker is never empty")
    func venueOptionsKeepCurrentVenue() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        var workout = try BuiltInWorkoutTemplates.easyRun.instantiate()
        workout.venue = .outdoor(nil)
        try await model.add(workout)
        let plan = PlannedActivity(workoutID: workout.id, date: day(3))
        try await model.add(plan)

        let viewModel = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: nil)

        #expect(viewModel.venueOptions.first == .outdoor(nil))
        #expect(viewModel.venueOptions.dropFirst().elementsEqual(viewModel.venueChoices))
    }

    @Test("renaming in edit mode keeps the workout's venue, and a workout without a template can't change it")
    func renameKeepsVenue() async throws {
        let (_, model) = await makeModel()
        try await model.load(in: day(-7)...day(14))
        let creating = PlannedWorkoutSheetViewModel(model: model, date: day(3), scheduler: nil)
        creating.selectedTemplate = BuiltInWorkoutTemplates.easyRun
        creating.venue = .indoor(.treadmill)
        #expect(await creating.save(asOf: day(0)))
        let plan = try #require(model.plans.last)

        let renaming = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: nil)
        renaming.workoutName = "Shakeout"
        #expect(await renaming.save(asOf: day(0)))
        let saved = try #require(model.plans.first { $0.id == plan.id })
        #expect(model.workouts.first { $0.id == saved.workoutID }?.venue == .indoor(.treadmill))

        let handmade = StructuredWorkout(name: "By hand", sport: .running, venue: .outdoor(.road), blocks: [])
        try await model.add(handmade)
        let handmadePlan = PlannedActivity(workoutID: handmade.id, date: day(4))
        try await model.add(handmadePlan)
        let editing = PlannedWorkoutSheetViewModel(model: model, editing: handmadePlan, scheduler: nil)
        #expect(editing.venue == .outdoor(.road))
        #expect(editing.venueChoices.isEmpty)
        #expect(editing.sport == .running)
    }
}

@MainActor
@Suite("PlannedWorkoutSheetViewModel parameter snapping (MVP2-106)")
struct PlannedWorkoutSheetParameterSnappingTests {
    private func makeViewModel(template: WorkoutTemplate) -> PlannedWorkoutSheetViewModel {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store
        )
        let model = TrainingModel(stores: stores, athlete: .fixture(restingHeartRateBPM: 50, maxHeartRateBPM: 190))
        let viewModel = PlannedWorkoutSheetViewModel(model: model, templates: [template], scheduler: nil)
        viewModel.selectedTemplate = template
        return viewModel
    }

    @Test("a value off a notch lands on it, whichever control sent it")
    func offNotchValueSnaps() throws {
        let template = BuiltInWorkoutTemplates.hillRepetitionRun
        let rest = try #require(template.parameters.first { $0.key == "rest" })
        let viewModel = makeViewModel(template: template)

        viewModel.setParameterValue(rest.sliderRange.lowerBound + 2.4, forKey: "rest")

        #expect(viewModel.parameterValues["rest"] == rest.snapped(rest.sliderRange.lowerBound + 2.4, kind: template.kind))
        #expect(viewModel.parameterValues["rest"] == rest.sliderRange.lowerBound)
    }

    @Test("a value outside the range is kept as given, not clamped")
    func outOfRangeValueIsKept() throws {
        let template = BuiltInWorkoutTemplates.easyRun
        let duration = try #require(template.parameters.first { $0.key == "duration" })
        let viewModel = makeViewModel(template: template)
        let beyond = duration.sliderRange.upperBound + 5 * 60

        viewModel.setParameterValue(beyond, forKey: "duration")

        #expect(viewModel.parameterValues["duration"] == beyond)
    }
}
