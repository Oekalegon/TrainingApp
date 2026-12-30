import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("CreatePlanViewModel (MVP5-146)")
struct CreatePlanViewModelTests {
    /// A Tuesday, 22:13 UTC.
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .init(identifier: "UTC")!
        return calendar
    }

    private func day(_ offset: Int) -> Date {
        utc.date(byAdding: .day, value: offset, to: utc.startOfDay(for: now))!
    }

    private var athleteAvailability: RunAvailability {
        var availability = RunAvailability()
        for weekday in [Weekday.tuesday, .thursday, .sunday] { availability[weekday] = [.morning] }
        return availability
    }

    private func makeModel(
        trainingPlans: Bool = true, thresholdPace: Double? = nil, raceStore: (any RaceStore)? = nil,
        planStore: (any TrainingPlanStore)? = nil
    ) async throws -> (InMemoryStore, TrainingModel) {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store, cycleStore: store, raceStore: raceStore ?? store,
            athleteStore: store, trainingPlanStore: trainingPlans ? (planStore ?? store) : nil
        )
        var athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC", restingHeartRateBPM: 50, maxHeartRateBPM: 190)
        athlete.runAvailability = athleteAvailability
        if let thresholdPace { athlete.paceModel.thresholdPaceSecondsPerKilometer = thresholdPace }
        try await store.save(athlete)
        let model = TrainingModel(stores: stores, athlete: athlete)
        try await model.load(in: day(-30)...day(200), asOf: now)
        return (store, model)
    }

    private func makeViewModel(
        _ model: TrainingModel, generator: @escaping PlanGenerating = { try await PlanGenerator.generate($0) }
    ) -> CreatePlanViewModel {
        let now = now
        return CreatePlanViewModel(model: model, generator: generator, now: { now })
    }

    private func race(_ name: String, in days: Int, _ priority: RacePriority = .primary, meters: Double = Race.marathonDistanceMeters) -> Race {
        Race(name: name, date: day(days), priority: priority, distanceMeters: meters)
    }

    /// A view model with `races` stored and loaded, the first primary one ticked.
    private func loaded(_ races: [Race], generator: @escaping PlanGenerating = { try await PlanGenerator.generate($0) }) async throws -> (InMemoryStore, TrainingModel, CreatePlanViewModel) {
        let (store, model) = try await makeModel()
        try await store.upsert(races)
        let viewModel = makeViewModel(model, generator: generator)
        // The peak is required (MVP5-162); the starting volume is pre-filled.
        viewModel.peak = PeakVolumeDraft(measure: .duration, text: "10")
        await viewModel.load()
        return (store, model, viewModel)
    }

    // MARK: Defaults and overrides

    @Test("the plan's availability starts as the athlete's and stays valid")
    func availabilityPrefilled() async throws {
        let (_, model) = try await makeModel()
        let viewModel = makeViewModel(model)

        #expect(viewModel.preferences.runAvailability == athleteAvailability)
        #expect(!viewModel.hasAvailabilityOverride)
        #expect(viewModel.problem(in: .preferences) == nil)
    }

    @Test("changing the availability for the plan never writes back to the athlete, and can be reset")
    func overrideIsPlanOnly() async throws {
        let (_, model) = try await makeModel()
        let viewModel = makeViewModel(model)
        var changed = RunAvailability()
        changed[.monday] = [.evening]

        viewModel.setAvailability(changed)

        #expect(viewModel.hasAvailabilityOverride)
        #expect(model.athlete.runAvailability == athleteAvailability)
        viewModel.resetAvailability()
        #expect(!viewModel.hasAvailabilityOverride)
    }

    @Test("the day-screen editor, wired the way the wizard wires it, edits the plan's availability only")
    func editorEditsPlanOnly() async throws {
        let (_, model) = try await makeModel()
        let viewModel = makeViewModel(model)
        let editor = RunAvailabilityEditor(
            saved: { viewModel.preferences.runAvailability },
            save: { viewModel.setAvailability($0); return true }
        )

        await editor.toggleDay(.monday)

        #expect(viewModel.preferences.runAvailability.isAvailable(on: .monday))
        #expect(editor.shown.isAvailable(on: .monday))
        #expect(!model.athlete.runAvailability.isAvailable(on: .monday))
        #expect(viewModel.hasAvailabilityOverride)
    }

    @Test("an empty availability blocks the preferences step")
    func emptyAvailabilityBlocks() async throws {
        let (_, model) = try await makeModel()
        let viewModel = makeViewModel(model)
        viewModel.setAvailability(RunAvailability())

        #expect(viewModel.problem(in: .preferences) != nil)
    }

    // MARK: Start date

    @Test("the start date defaults to today, is normalised to the start of a day and can't be in the past")
    func startDate() async throws {
        let (_, model) = try await makeModel()
        let viewModel = makeViewModel(model)

        #expect(viewModel.startDate == day(0))
        #expect(viewModel.problem(in: .startDate) == nil)
        viewModel.startDate = day(3).addingTimeInterval(7200)
        #expect(viewModel.startDate == day(3))
        viewModel.startDate = day(-2)
        #expect(viewModel.problem(in: .startDate) != nil)
    }

    // MARK: Races

    @Test("the nearest primary upcoming race is ticked after loading; earlier races are not offered")
    func loadsRaces() async throws {
        let (_, _, viewModel) = try await loaded([
            race("Old", in: -10), race("Tune-up", in: 40, .secondary), race("Marathon", in: 90), race("Later", in: 150)
        ])

        #expect(viewModel.upcomingRaces.map(\.name) == ["Tune-up", "Marathon", "Later"])
        #expect(viewModel.targetRace?.name == "Marathon")
        #expect(viewModel.problem(in: .races) == nil)
    }

    @Test("with no race ticked the races step names what is missing")
    func noRace() async throws {
        let (_, _, viewModel) = try await loaded([race("Tune-up", in: 40, .secondary)])

        #expect(viewModel.targetRace == nil)
        #expect(viewModel.problem(in: .races) != nil)
    }

    @Test("two primary races are refused until one is made secondary again, for this plan only")
    func twoPrimaries() async throws {
        let target = race("Spring", in: 80)
        let tuneUp = race("Tune-up", in: 50, .secondary)
        let (store, _, viewModel) = try await loaded([target, tuneUp])
        viewModel.toggle(tuneUp)
        #expect(viewModel.problem(in: .races) == nil)

        viewModel.setPriority(.primary, of: tuneUp)
        #expect(viewModel.problem(in: .races) != nil)
        #expect(viewModel.targetRace?.id == tuneUp.id)
        // The earlier race is now the target, so the later primary is outside the window.
        #expect(viewModel.windowState(of: target) == .afterTarget)

        viewModel.setPriority(.secondary, of: tuneUp)
        #expect(viewModel.problem(in: .races) == nil)
        #expect(viewModel.targetRace?.id == target.id)
        #expect(viewModel.includedRaces.map(\.priority) == [.secondary, .primary])
        let stored = try await store.races(in: day(0)...day(200))
        #expect(stored.first { $0.id == tuneUp.id }?.priority == .secondary)
    }

    @Test("a race made primary for this plan alone leaves the stored race as it was")
    func priorityOverrideIsPlanOnly() async throws {
        let tertiary = race("Parkrun", in: 30, .tertiary, meters: 5000)
        let (store, _, viewModel) = try await loaded([tertiary, race("Target", in: 90)])
        viewModel.toggle(tertiary)

        viewModel.setPriority(.secondary, of: tertiary)

        #expect(viewModel.includedRaces.first?.priority == .secondary)
        let stored = try await store.races(in: day(0)...day(200))
        #expect(stored.first { $0.id == tertiary.id }?.priority == .tertiary)
    }

    @Test("races after the target are outside the window and can't be ticked; those before the start are too")
    func raceWindow() async throws {
        let before = race("Before", in: 10, .secondary)
        let inside = race("Inside", in: 40, .secondary)
        let target = race("Target", in: 90)
        let after = race("After", in: 120, .secondary)
        let (_, _, viewModel) = try await loaded([before, inside, target, after])

        #expect(viewModel.windowState(of: inside) == .inWindow)
        #expect(viewModel.windowState(of: target) == .inWindow)
        #expect(viewModel.windowState(of: after) == .afterTarget)
        viewModel.toggle(after)
        #expect(!viewModel.selectedRaceIDs.contains(after.id))
        viewModel.toggle(inside)
        #expect(viewModel.includedRaces.map(\.name) == ["Inside", "Target"])

        viewModel.startDate = day(20)
        #expect(viewModel.windowState(of: before) == .beforeStart)
        viewModel.toggle(before)
        #expect(!viewModel.selectedRaceIDs.contains(before.id))
    }

    @Test("a ticked race that the start date moves past drops out of the included races")
    func startMovesPastRace() async throws {
        let inside = race("Inside", in: 15, .secondary)
        let (_, _, viewModel) = try await loaded([inside, race("Target", in: 90)])
        viewModel.toggle(inside)
        #expect(viewModel.includedRaces.count == 2)

        viewModel.startDate = day(30)

        #expect(viewModel.includedRaces.map(\.name) == ["Target"])
        #expect(viewModel.excludedRaces.map(\.name) == ["Inside"])
    }

    @Test("a race added from the shortcut is read back and ticked")
    func addedRaceIsSelected() async throws {
        let (store, model, viewModel) = try await loaded([race("Target", in: 90)])
        let added = race("Tune-up", in: 40, .secondary)
        try await store.upsert([added])
        _ = model

        await viewModel.raceWasAdded(added)

        #expect(viewModel.selectedRaceIDs.contains(added.id))
        #expect(viewModel.includedRaces.map(\.name) == ["Tune-up", "Target"])
    }

    // MARK: Paradigm

    @Test("triphasic warns for a race with no profiles of its own, such as 35 km; 80/20 does not")
    func calibrationWarning() async throws {
        let (_, _, viewModel) = try await loaded([race("35K", in: 90, meters: 35_000)])

        viewModel.paradigm = .triphasic
        #expect(viewModel.calibrationWarning != nil)
        viewModel.paradigm = .polarized8020
        #expect(viewModel.calibrationWarning == nil)
    }

    @Test("triphasic does not warn for a 5K, a 10K or a half marathon: they have their own session profiles (MVP5-154)")
    func noCalibrationWarningForShortRaces() async throws {
        for meters in [5_000.0, 10_000, 21_097.5] {
            let (_, _, viewModel) = try await loaded([race("Race", in: 90, meters: meters)])
            viewModel.paradigm = .triphasic
            #expect(viewModel.calibrationWarning == nil, "\(meters)")
        }
    }

    @Test("the macro fills the lead time with base and keeps the paradigm's fixed phases")
    func macroLayout() {
        let triphasic = PlanMacro.template(for: .triphasic, microLengthDays: 7, leadTimeDays: 20 * 7, includeConditioning: false)
        #expect(triphasic.mesoBlocks.map(\.phase) == [.base, .structural, .specific, .taper])
        #expect(triphasic.mesoBlocks.map(\.microCount) == [7, 6, 6, 1])

        let tenDay = PlanMacro.template(for: .triphasic, microLengthDays: 10, leadTimeDays: 200, includeConditioning: false)
        #expect(tenDay.mesoBlocks.first { $0.phase == .structural }?.microCount == 4)
        #expect(tenDay.mesoBlocks.first { $0.phase == .base }?.microCount == 20 - 4 - 4 - 1)

        let conditioned = PlanMacro.template(for: .triphasic, microLengthDays: 7, leadTimeDays: 30 * 7, includeConditioning: true)
        #expect(conditioned.mesoBlocks.map(\.phase) == [.conditioning, .base, .structural, .specific, .taper])

        let polarized = PlanMacro.template(for: .polarized8020, microLengthDays: 7, leadTimeDays: 16 * 7, includeConditioning: false)
        #expect(polarized.mesoBlocks.map(\.phase) == [.base, .build, .peak, .taper])
        #expect(polarized.mesoBlocks.map(\.microCount) == [7, 5, 3, 1])

        let short = PlanMacro.template(for: .triphasic, microLengthDays: 7, leadTimeDays: 5 * 7, includeConditioning: false)
        #expect(short.mesoBlocks.map(\.phase) == [.structural, .specific, .taper])
    }

    // MARK: Peak volume

    @Test("a peak in hours becomes the plan's weekly maximum and the generator's peak, from the starting volume entered")
    func peakInHours() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        viewModel.peak = PeakVolumeDraft(measure: .duration, text: "6")
        viewModel.startVolume = PeakVolumeDraft(measure: .duration, text: "2.5")

        let request = try #require(viewModel.makeRequest())

        #expect(request.preferences.maxWeeklyVolume[.running] == VolumeTarget(measure: .durationSeconds, amount: 6 * 3600))
        #expect(request.peakVolume.amount == 6 * 3600)
        #expect(request.startingVolume == VolumeTarget(measure: .durationSeconds, amount: 2.5 * 3600))
        #expect(viewModel.preferences.maxWeeklyVolume.isEmpty)
    }

    @Test("a peak in distance plans in distance: the weekly maximum, the peak and the starting volume are meters")
    func peakInDistance() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        viewModel.peak = PeakVolumeDraft(measure: .distance, text: "60", distanceSystem: .metric)

        let request = try #require(viewModel.makeRequest())

        #expect(request.preferences.maxWeeklyVolume[.running] == VolumeTarget(measure: .distanceMeters, amount: 60_000))
        #expect(request.peakVolume == VolumeTarget(measure: .distanceMeters, amount: 60_000))
        #expect(request.startingVolume.measure == .distanceMeters)
        #expect(request.startingVolume.amount <= 60_000)
    }

    @Test("the request carries the measurement system, so the planned workouts' titles use km or miles")
    func requestCarriesDistanceSystem() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        viewModel.peak = PeakVolumeDraft(measure: .duration, text: "6")
        viewModel.startVolume = PeakVolumeDraft(measure: .duration, text: "2.5")

        viewModel.distanceSystem = .imperial
        #expect(try #require(viewModel.makeRequest()).distanceSystem == .imperial)
        viewModel.distanceSystem = .metric
        #expect(try #require(viewModel.makeRequest()).distanceSystem == .metric)
    }

    @Test("the peak is required: empty blocks the step, and a TRIMP peak, which the generator can't use, does too")
    func peakRequired() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        viewModel.peak = PeakVolumeDraft(measure: .duration, text: "")
        #expect(viewModel.problem(in: .peakVolume) == "Enter the most you want to run in a week.")
        #expect(viewModel.makeRequest() == nil)

        viewModel.peak = PeakVolumeDraft(measure: .trimp, text: "400")
        #expect(viewModel.problem(in: .peakVolume) != nil)
        #expect(viewModel.makeRequest() == nil)

        viewModel.peak = PeakVolumeDraft(measure: .duration, text: "6")
        #expect(viewModel.problem(in: .peakVolume) == nil)
    }

    @Test("the peak field starts in time, not the draft's default TRIMP that the generator does not plan by")
    func peakStartsInTime() async throws {
        let (_, model) = try await makeModel()

        #expect(makeViewModel(model).peak.measure == .duration)
    }

    @Test("an invalid peak blocks its step")
    func invalidPeak() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        viewModel.peak = PeakVolumeDraft(measure: .duration, text: "abc")
        #expect(viewModel.problem(in: .peakVolume) != nil)
        viewModel.peak = PeakVolumeDraft(measure: .duration, text: "99")
        #expect(viewModel.problem(in: .peakVolume) != nil)
    }

    @Test("the starting volume is pre-filled from the last four weeks, in the measure of the peak, until the athlete types their own")
    func startingVolumePrefill() async throws {
        let (store, model, viewModel) = try await loaded([race("Target", in: 120)])
        #expect(viewModel.startVolume.text == "3.0")   // no running: the three-hour fallback
        try await store.upsert([Activity(source: .manual, sport: .running, start: day(-5), duration: 8 * 3600)])
        try await model.load(in: day(-30)...day(200), asOf: now)

        await viewModel.load()
        #expect(viewModel.startVolume.text == "2.0")   // 8 h over 4 weeks

        viewModel.peak = PeakVolumeDraft(measure: .distance, text: "60", distanceSystem: .metric)
        #expect(viewModel.startVolume.measure == .distance)
        let km = try #require(Double(viewModel.startVolume.text))
        #expect(km > 0)

        viewModel.startVolume.text = "5"
        await viewModel.load()
        #expect(viewModel.startVolume.text == "5")     // typed: not overwritten by a later read

        viewModel.peak = PeakVolumeDraft(measure: .duration, text: "6")
        #expect(viewModel.startVolume.measure == .duration)
        #expect(viewModel.startVolume.text == "2.0")   // a new measure starts again from the running
    }

    @Test("without a usable easy pace a distance start is left empty in the peak's measure, never a time read as meters")
    func startingVolumeWithoutPace() async throws {
        let (store, model) = try await makeModel(thresholdPace: 0)
        try await store.upsert([race("Target", in: 120)])
        try await store.upsert([Activity(source: .manual, sport: .running, start: day(-5), duration: 8 * 3600)])
        try await model.load(in: day(-30)...day(200), asOf: now)
        let viewModel = makeViewModel(model)
        viewModel.peak = PeakVolumeDraft(measure: .duration, text: "10")
        await viewModel.load()
        #expect(viewModel.startVolume.text == "2.0")

        viewModel.peak = PeakVolumeDraft(measure: .distance, text: "60", distanceSystem: .metric)

        #expect(viewModel.startVolume.measure == .distance)
        #expect(viewModel.startVolume.text.isEmpty)
        #expect(viewModel.makeRequest() == nil)
        #expect(viewModel.problem(in: .peakVolume) == "Enter the weekly volume to start from.")
        viewModel.startVolume.text = "20"
        #expect(try #require(viewModel.makeRequest()).startingVolume == VolumeTarget(measure: .distanceMeters, amount: 20_000))
    }

    @Test("a start in another measure than the peak is a problem and makes no request")
    func startingVolumeMeasureMismatch() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        viewModel.peak = PeakVolumeDraft(measure: .distance, text: "60", distanceSystem: .metric)
        viewModel.startVolume = PeakVolumeDraft(measure: .duration, text: "3")

        #expect(viewModel.problem(in: .peakVolume) == "Enter the starting volume in km.")
        #expect(viewModel.makeRequest() == nil)
    }

    @Test("changing the distance unit fills the start again in the new unit")
    func startingVolumeFollowsDistanceUnit() async throws {
        let (store, model, viewModel) = try await loaded([race("Target", in: 120)])
        try await store.upsert([Activity(source: .manual, sport: .running, start: day(-5), duration: 8 * 3600)])
        try await model.load(in: day(-30)...day(200), asOf: now)
        viewModel.peak = PeakVolumeDraft(measure: .distance, text: "60", distanceSystem: .metric)
        await viewModel.load()
        let km = try #require(Double(viewModel.startVolume.text))

        viewModel.peak = PeakVolumeDraft(measure: .distance, text: "40", distanceSystem: .imperial)

        let miles = try #require(Double(viewModel.startVolume.text))
        #expect(viewModel.startVolume.distanceSystem == .imperial)
        #expect(abs(miles - km / 1.609344) < 0.1)
    }

    @Test("a failed races read is reported and still fills the starting volume from the runs")
    func startingVolumeWhenRacesFail() async throws {
        let base = InMemoryStore()
        let races = FailingRaceReadStore(base: base)
        let (store, model) = try await makeModel(raceStore: races)
        try await store.upsert([Activity(source: .manual, sport: .running, start: day(-5), duration: 8 * 3600)])
        try await model.load(in: day(-30)...day(200), asOf: now)
        let viewModel = makeViewModel(model)
        await races.setFailsReads(true)

        await viewModel.load()

        #expect(viewModel.loadError != nil)
        #expect(viewModel.startVolume.text == "2.0")
    }

    @Test("a start equal to the peak is allowed, only a start above it is not")
    func startingVolumeEqualToPeak() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        viewModel.startVolume.text = "10"
        #expect(viewModel.problem(in: .peakVolume) == nil)
        #expect(viewModel.makeRequest() != nil)
    }

    @Test("the volume step shows its own problem only when no field already shows one")
    func volumeStepProblem() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        viewModel.startVolume.text = "abc"
        #expect(viewModel.problem(in: .peakVolume) != nil)
        #expect(viewModel.volumeStepProblem == nil)   // the field's own message shows it

        viewModel.startVolume.text = ""
        #expect(viewModel.volumeStepProblem == "Enter the weekly volume to start from.")
        viewModel.startVolume.text = "11"
        #expect(viewModel.volumeStepProblem == "The starting volume is above your peak.")
    }

    @Test("the starting volume is required and may not be above the peak; changing it hides a proposal")
    func startingVolumeRules() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        await viewModel.generate()
        #expect(viewModel.proposal != nil)

        viewModel.startVolume.text = "4"
        #expect(viewModel.proposal == nil)

        viewModel.startVolume.text = ""
        #expect(viewModel.problem(in: .peakVolume) == "Enter the weekly volume to start from.")
        viewModel.startVolume.text = "abc"
        #expect(viewModel.problem(in: .peakVolume) != nil)
        viewModel.startVolume.text = "11"
        #expect(viewModel.problem(in: .peakVolume) == "The starting volume is above your peak.")
        #expect(viewModel.makeRequest() == nil)
        viewModel.startVolume.text = "10"
        #expect(viewModel.problem(in: .peakVolume) == nil)
    }

    @Test("the starting volume is the last four weeks of running averaged, else three hours")
    func startingVolume() async throws {
        let (store, model) = try await makeModel()
        let viewModel = makeViewModel(model)
        #expect(viewModel.startingVolume(asOf: day(0)) == CreatePlanViewModel.fallbackStartingVolume)

        let run = Activity(source: .manual, sport: .running, start: day(-5), duration: 4 * 3600)
        let ride = Activity(source: .manual, sport: .cycling, start: day(-6), duration: 9 * 3600)
        try await store.upsert([run, ride])
        try await model.load(in: day(-30)...day(200), asOf: now)

        #expect(viewModel.startingVolume(asOf: day(0)) == 3600)
    }

    @Test("runs per week and special blocks go into the request, and changing them hides a proposal")
    func runsPerWeekAndSpecialBlocks() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        viewModel.paradigm = .triphasic
        #expect(try #require(viewModel.makeRequest()).preferences.runsPerWeek == nil)
        #expect(try #require(viewModel.makeRequest()).preferences.specialBlocks == 0)
        await viewModel.generate()
        #expect(viewModel.proposal != nil)

        viewModel.runsPerWeek = 3
        #expect(viewModel.proposal == nil)
        viewModel.preferences.specialBlocks = 2

        let request = try #require(viewModel.makeRequest())
        #expect(request.preferences.runsPerWeek == 3)
        #expect(request.preferences.specialBlocks == 2)
        #expect(viewModel.maxRunsPerWeek >= 1)
    }

    @Test("runs per week may exceed the days: two runs a day count, and a value above the new maximum reads as the maximum")
    func runsPerWeekCap() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        var availability = RunAvailability().togglingDay(.monday).togglingDay(.wednesday)
        availability = availability.settingRuns(2, on: .monday)
        viewModel.setAvailability(availability)
        #expect(viewModel.maxRunsPerWeek == 3)

        viewModel.runsPerWeek = 3
        #expect(viewModel.runsPerWeek == 3)
        #expect(try #require(viewModel.makeRequest()).preferences.runsPerWeek == 3)

        // A day switched off lowers the maximum; the kept 3 reads as 2 and is sent as 2.
        viewModel.setAvailability(availability.togglingDay(.wednesday))
        #expect(viewModel.maxRunsPerWeek == 2)
        #expect(viewModel.runsPerWeek == 2)
        #expect(try #require(viewModel.makeRequest()).preferences.runsPerWeek == 2)
    }

    @Test("special blocks are offered only where the approach has a specific phase, and a kept count is not sent for 80/20")
    func specialBlocksNeedSpecificPhase() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        viewModel.paradigm = .triphasic
        #expect(viewModel.offersSpecialBlocks)
        await viewModel.generate()
        #expect(viewModel.proposal != nil)
        viewModel.specialBlocks = 2
        #expect(viewModel.proposal == nil)
        #expect(try #require(viewModel.makeRequest()).preferences.specialBlocks == 2)

        viewModel.paradigm = .polarized8020
        #expect(!viewModel.offersSpecialBlocks)
        #expect(viewModel.specialBlocks == 0)
        #expect(try #require(viewModel.makeRequest()).preferences.specialBlocks == 0)

        viewModel.specialBlocks = 7
        #expect(viewModel.preferences.specialBlocks == 2)
    }

    @Test("a day kept free in this plan's availability reaches the request")
    func keepFreeReachesRequest() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        viewModel.setAvailability(RunAvailability().togglingDay(.monday).togglingDay(.tuesday).settingPreferablyFree(true, on: .monday))

        let availability = try #require(viewModel.makeRequest()).preferences.runAvailability
        #expect(availability.isPreferablyFree(.monday))
        #expect(!availability.isPreferablyFree(.tuesday))
    }

    @Test("the current volume of a conditioning phase is in meters when the peak is in distance")
    func currentVolumeInDistance() async throws {
        let (store, model, viewModel) = try await loaded([race("Target", in: 120)])
        try await store.upsert([
            Activity(source: .manual, sport: .running, start: day(-25), duration: 3 * 3600),
            Activity(source: .manual, sport: .running, start: day(-18), duration: 3 * 3600),
            Activity(source: .manual, sport: .running, start: day(-5), duration: 3600),
        ])
        try await model.load(in: day(-30)...day(200), asOf: now)
        viewModel.preferences.includeConditioning = true
        viewModel.peak = PeakVolumeDraft(measure: .distance, text: "60", distanceSystem: .metric)

        let request = try #require(viewModel.makeRequest())
        let current = try #require(request.currentVolume)
        #expect(current.measure == .distanceMeters)
        #expect(current.amount > 0)
        #expect(current.amount < request.startingVolume.amount)
    }

    @Test("the special block copy follows the target: an ultra gets back-to-back long runs")
    func ultraTarget() async throws {
        let (_, _, marathon) = try await loaded([race("Marathon", in: 120)])
        let (_, _, ultra) = try await loaded([race("Ultra", in: 120, meters: 50_000)])

        #expect(!marathon.targetIsUltra)
        #expect(ultra.targetIsUltra)
    }

    @Test("a conditioning phase builds up from the last two weeks of running, only when that is below the starting volume")
    func currentVolumeForConditioning() async throws {
        let (store, model, viewModel) = try await loaded([race("Target", in: 120)])
        // 6 h in the weeks 3 and 4 back, 1 h in the last two: the base starts at 7 h / 4 weeks, the athlete runs 30 min a week now.
        try await store.upsert([
            Activity(source: .manual, sport: .running, start: day(-25), duration: 3 * 3600),
            Activity(source: .manual, sport: .running, start: day(-18), duration: 3 * 3600),
            Activity(source: .manual, sport: .running, start: day(-5), duration: 3600),
        ])
        try await model.load(in: day(-30)...day(200), asOf: now)
        await viewModel.load()   // the pre-filled starting volume reads the runs: 1.75 h, shown as 1.8

        #expect(try #require(viewModel.makeRequest()).currentVolume == nil)

        viewModel.preferences.includeConditioning = true
        let request = try #require(viewModel.makeRequest())
        #expect(request.currentVolume == VolumeTarget(measure: .durationSeconds, amount: 1800))
        #expect(request.startingVolume.amount == 1.8 * 3600)

        // Running as much now as before: nothing to build up.
        try await store.upsert([Activity(source: .manual, sport: .running, start: day(-6), duration: 20 * 3600)])
        try await model.load(in: day(-30)...day(200), asOf: now)
        await viewModel.load()
        #expect(try #require(viewModel.makeRequest()).currentVolume == nil)
    }

    // MARK: Preview and activation (MVP5-121)

    /// An active plan "Live" with `count` daily "Steady run" workouts from tomorrow.
    private func addActivePlan(count: Int, to model: TrainingModel, store: InMemoryStore) async throws -> TrainingPlan {
        let plan = try await model.createTrainingPlan(named: "Live", status: .active, asOf: now)
        let steady = StructuredWorkout(
            name: "Steady run", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(3600), target: .heartRateZone(2))])]
        )
        try await store.upsert([steady])
        try await store.upsert((0..<count).map { PlannedActivity(workoutID: steady.id, date: day(1 + $0), planID: plan.id) })
        try await model.load(in: day(-30)...day(200), asOf: now)
        return plan
    }

    @Test("the preview has the micro-cycles with all the workouts, the projected form, and no replacement without an active plan")
    func previewDetails() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        #expect(viewModel.details == nil)
        await viewModel.generate()

        let details = try #require(viewModel.details)
        let proposal = try #require(viewModel.proposal)
        #expect(!details.micros.isEmpty)
        #expect(details.micros.reduce(0) { $0 + $1.items.count } == proposal.candidate.plannedActivities.count)
        #expect(details.micros.allSatisfy { micro in micro.items.allSatisfy { micro.dates.lowerBound <= $0.day && $0.day <= micro.dates.upperBound } })
        #expect(zip(details.micros, details.micros.dropFirst()).allSatisfy { $0.dates.lowerBound < $1.dates.lowerBound })
        #expect(details.micros.map(\.name) == (1...details.micros.count).map { "Micro-cycle \($0)" })
        #expect(details.form.count > 1)
        #expect(details.peakCTL != nil)
        #expect(details.replacement == nil)
        #expect(viewModel.previewNote == nil)

        viewModel.microLength = 14
        #expect(viewModel.details == nil)   // like the proposal, hidden when a choice changes
    }

    @Test("the preview names the active plan's upcoming workouts that activating would replace")
    func previewReplacement() async throws {
        let (store, model, viewModel) = try await loaded([race("Target", in: 120)])
        _ = try await addActivePlan(count: 3, to: model, store: store)

        await viewModel.generate()

        let replacement = try #require(viewModel.details?.replacement)
        #expect(replacement.planName == "Live")
        #expect(replacement.items.map(\.title) == ["Steady run", "Steady run", "Steady run"])
        #expect(replacement.items.map(\.day) == [day(1), day(2), day(3)])
        #expect(!replacement.isFollowed)
        #expect(PlanPreviewSections.replacementText(replacement).contains("becomes a draft"))
    }

    @Test("activating stores the plan as the active one, the old active plan becomes a draft, and the model is changed once")
    func activate() async throws {
        let (_, _, seed) = try await loaded([race("Target", in: 120)])
        await seed.generate()
        var made = try #require(seed.proposal)
        made.evaluation = PlanEvaluation(findings: [])
        let clean = made
        let (store, model, viewModel) = try await loaded([race("Target", in: 120)], generator: { _ in clean })
        let old = try await addActivePlan(count: 2, to: model, store: store)
        await viewModel.generate()
        #expect(viewModel.isAcceptable)
        #expect(viewModel.canActivate)

        let plan = try #require(await viewModel.commit(activate: true))

        #expect(plan.status == .active)
        #expect(viewModel.committedPlan?.id == plan.id)
        #expect(model.activeTrainingPlan?.id == plan.id)
        #expect(model.trainingPlans.first { $0.id == old.id }?.status == .draft)
        #expect(await viewModel.commit(activate: true) == nil)   // a second call does nothing
    }

    @Test("a plan with risks can be saved as a draft but activated only when the risks are accepted, and the acceptance does not carry over")
    func activateWithRisks() async throws {
        let (_, _, seed) = try await loaded([race("Target", in: 120)])
        await seed.generate()
        var made = try #require(seed.proposal)
        made.evaluation = PlanEvaluation(findings: [PlanFinding(day: day(10), rule: .monotony, severity: .risk, value: 9, threshold: 7)])
        let risky = made
        let generator: PlanGenerating = { _ in risky }
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)], generator: generator)
        await viewModel.generate()

        #expect(!viewModel.isAcceptable)
        #expect(!viewModel.canActivate)
        #expect(await viewModel.commit(activate: true) == nil)
        #expect(viewModel.failure == "Accept the risks to activate this plan.")

        viewModel.acceptsRisks = true
        #expect(viewModel.canActivate)
        await viewModel.generate()
        #expect(!viewModel.acceptsRisks)   // a new proposal asks again
        #expect(!viewModel.canActivate)

        viewModel.acceptsRisks = true
        let plan = try #require(await viewModel.commit(activate: true))
        #expect(plan.status == .active)
    }

    @Test("when the preview can't be read, the note says so, activation is off, a draft still works, and the note goes with the proposal")
    func previewNoteWhenReadFails() async throws {
        let base = InMemoryStore()
        let plans = FailingTrainingPlanStore(base: base)
        let (store, model) = try await makeModel(planStore: plans)
        try await store.upsert([race("Target", in: 120)])
        let viewModel = makeViewModel(model)
        viewModel.peak = PeakVolumeDraft(measure: .duration, text: "10")
        await viewModel.load()
        await plans.setFailsReads(true)

        await viewModel.generate()

        #expect(viewModel.proposal != nil)
        #expect(viewModel.details == nil)
        #expect(viewModel.previewNote?.hasPrefix("Couldn't check what the plan would replace") == true)
        #expect(!viewModel.canActivate)
        viewModel.acceptsRisks = true
        #expect(!viewModel.canActivate)
        #expect(await viewModel.commit(activate: true) == nil)

        viewModel.microLength = 14
        #expect(viewModel.previewNote == nil)   // the note belongs to the choices it was made for

        viewModel.microLength = 7
        await plans.setFailsReads(false)
        await viewModel.generate()
        #expect(viewModel.previewNote == nil)
        #expect(viewModel.details != nil)
    }

    @Test("an activation that fails to store is reported, leaves no plan, and can be tried again")
    func activateFailure() async throws {
        let base = InMemoryStore()
        let plans = FailingTrainingPlanStore(base: base)
        let (_, _, seed) = try await loaded([race("Target", in: 120)])
        await seed.generate()
        var made = try #require(seed.proposal)
        made.evaluation = PlanEvaluation(findings: [])
        let clean = made
        let (store, model) = try await makeModel(planStore: plans)
        try await store.upsert([race("Target", in: 120)])
        let viewModel = CreatePlanViewModel(model: model, generator: { _ in clean }, now: { [now] in now })
        viewModel.peak = PeakVolumeDraft(measure: .duration, text: "10")
        await viewModel.load()
        await viewModel.generate()
        await plans.setFailsInserts(true)

        #expect(await viewModel.commit(activate: true) == nil)

        #expect(viewModel.failure?.hasPrefix("Couldn't save the plan") == true)
        #expect(viewModel.committedPlan == nil)
        #expect(!viewModel.isCommitting)
        await plans.setFailsInserts(false)
        let plan = try #require(await viewModel.commit(activate: true))
        #expect(plan.status == .active)
    }

    @Test("what happens to the replaced plan is said for a followed plan, a plan with one workout and one with none")
    func replacementTexts() {
        func replacement(_ count: Int, followed: Bool) -> PlanPreviewDetails.Replacement {
            let items = (0..<count).map { PlanPreviewDetails.Item(id: UUID(), day: Date(timeIntervalSince1970: Double($0) * 86_400), title: "Run") }
            return PlanPreviewDetails.Replacement(planName: "Live", items: items, isFollowed: followed)
        }
        #expect(PlanPreviewSections.replacementText(replacement(1, followed: false)) == "\"Live\" is active now and has 1 upcoming workout that stops counting. It becomes a draft. Nothing is deleted.")
        #expect(PlanPreviewSections.replacementText(replacement(0, followed: false)).contains("has no upcoming workouts"))
        #expect(PlanPreviewSections.replacementText(replacement(4, followed: true)).contains("4 upcoming workouts that stop counting"))
        #expect(PlanPreviewSections.replacementText(replacement(4, followed: true)).contains("cancelled and kept as history"))
        #expect(PlanPreviewSections.consequenceText(replacement(4, followed: true)) == "\"Live\" is cancelled and kept as history.")
        #expect(PlanPreviewSections.consequenceText(replacement(0, followed: false)) == "\"Live\" becomes a draft. Nothing is deleted.")
    }

    @Test("a draft can be created from a plan with risks without accepting them")
    func draftWithRisks() async throws {
        let (_, _, seed) = try await loaded([race("Target", in: 120)])
        await seed.generate()
        var made = try #require(seed.proposal)
        made.evaluation = PlanEvaluation(findings: [PlanFinding(day: day(10), rule: .monotony, severity: .risk, value: 9, threshold: 7)])
        let risky = made
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)], generator: { _ in risky })
        await viewModel.generate()

        let plan = try #require(await viewModel.commit())

        #expect(plan.status == .draft)
    }

    // MARK: Steps

    @Test("the wizard moves forward only past complete steps and back at any time")
    func navigation() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        #expect(viewModel.step == .startDate)
        #expect(!viewModel.canGoBack)

        for expected in [CreatePlanStep.races, .paradigm, .preferences, .peakVolume, .review] {
            viewModel.next()
            #expect(viewModel.step == expected)
        }
        viewModel.next()
        #expect(viewModel.step == .review)
        viewModel.back()
        #expect(viewModel.step == .peakVolume)
    }

    @Test("an incomplete step stops next()")
    func nextStopsOnProblem() async throws {
        let (_, model) = try await makeModel()
        let viewModel = makeViewModel(model)
        await viewModel.load()
        viewModel.next()
        #expect(viewModel.step == .races)
        viewModel.next()
        #expect(viewModel.step == .races)
    }

    // MARK: Generate and commit

    @Test("changing the micro length changes the request's meso and hides the proposal")
    func microLengthChange() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        #expect(viewModel.makeRequest()?.meso.microLengthDays == 7)
        await viewModel.generate()
        #expect(viewModel.failure == nil)
        #expect(viewModel.proposal != nil)

        viewModel.microLength = 10

        #expect(viewModel.proposal == nil)
        #expect(viewModel.makeRequest()?.meso.microLengthDays == 10)
    }

    @Test("the meso-cycle pattern is 2:1 by default, and changing it changes the request's meso and hides the proposal (MAC-106)")
    func mesoPatternChange() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        viewModel.microLength = 10
        #expect(CreatePlanViewModel.mesoPatterns.map(\.name) == ["2:1", "3:1"])
        #expect(viewModel.mesoPattern == .twoToOne)
        #expect(viewModel.makeRequest()?.meso.microRoles == MesocycleTemplate.twoToOne.microRoles)
        await viewModel.generate()
        #expect(viewModel.proposal != nil)

        viewModel.mesoPattern = .threeToOne

        #expect(viewModel.proposal == nil)
        let meso = try #require(viewModel.makeRequest()?.meso)
        #expect(meso.name == "3:1")
        #expect(meso.microRoles == MesocycleTemplate.threeToOne.microRoles)
        #expect(meso.microLengthDays == 10)
    }

    @Test("a phase split into several meso-cycles is still one row in the review (MAC-106)")
    func phaseWithSeveralMesos() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])

        await viewModel.generate()

        let cycles = try #require(viewModel.proposal).candidate.cycles
        let summary = try #require(viewModel.summary)
        #expect(cycles.filter { $0.level == .meso }.count > summary.phases.count)
        #expect(Set(summary.phases.map(\.name)).count == summary.phases.count)
        #expect(summary.phases.reduce(0) { $0 + $1.microCount } == summary.microCount)
    }

    @Test("the review's micro-cycle list labels the micro-cycles that aren't build ones (MAC-106)")
    func recoveryMicrosAreLabelled() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])

        await viewModel.generate()

        let cycles = try #require(viewModel.proposal).candidate.cycles.filter { $0.level == .micro }
        let micros = try #require(viewModel.details).micros
        let recovery = Set(cycles.filter { $0.loadRole == .recovery }.map(\.id))
        #expect(!recovery.isEmpty)
        #expect(Set(micros.filter { $0.loadLabel == "Recovery" }.map(\.id)) == recovery)
        #expect(micros.allSatisfy { $0.title.contains(" · Recovery · ") == recovery.contains($0.id) })
        let build = Set(cycles.filter { $0.loadRole == .build }.map(\.id))
        #expect(micros.filter { build.contains($0.id) }.allSatisfy { $0.loadLabel == nil })
    }

    @Test("a micro-cycle's load is named unless it is build or the phase already says it (MAC-106)")
    func loadLabel() {
        func label(_ phase: CyclePhase, _ role: MicroLoadRole?) -> String? {
            TrainingCycle(level: .micro, phase: phase, loadRole: role, name: "Micro", dateRange: day(0)...day(6)).loadLabel
        }
        #expect(label(.base, .recovery) == "Recovery")
        #expect(label(.base, .taper) == "Taper")
        #expect(label(.recovery, .recovery) == nil)
        #expect(label(.taper, .taper) == nil)
        #expect(label(.base, .build) == nil)
        #expect(label(.base, nil) == nil)
    }

    @Test("the chosen meso-cycle pattern shapes the generated plan: 3:1 has fewer recovery micro-cycles (MAC-106)")
    func patternShapesThePlan() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        func recoveries() async throws -> Int {
            await viewModel.generate()
            return try #require(viewModel.proposal).candidate.cycles.filter { $0.level == .micro && $0.loadRole == .recovery }.count
        }

        let twoToOne = try await recoveries()
        viewModel.mesoPattern = .threeToOne
        let threeToOne = try await recoveries()

        #expect(threeToOne < twoToOne)
    }

    @Test("a meso-cycle pattern is spoken as its build and recovery micro-cycles (MAC-106)")
    func spokenPattern() {
        #expect(CreatePlanViewModel.mesoPatterns.map { CreatePlanViewModel.spokenName(of: $0) } == ["2 build, 1 recovery", "3 build, 1 recovery"])
    }

    @Test("generate builds a proposal the review can read, and the proposal follows the choices")
    func generates() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120), race("Tune-up", in: 50, .secondary)])
        viewModel.toggle(viewModel.upcomingRaces[0])

        await viewModel.generate()

        let summary = try #require(viewModel.summary)
        #expect(summary.microCount > 10)
        #expect(summary.microLengthDays == 7)
        #expect(summary.workoutCount > 0)
        #expect(!summary.phases.isEmpty)
        viewModel.paradigm = .triphasic
        #expect(viewModel.proposal == nil)
    }

    @Test("sessions that found no place are counted per reason, not listed for every micro-cycle")
    func compromisesAreGrouped() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        var oneDay = RunAvailability()
        oneDay[.monday] = [.morning]
        viewModel.setAvailability(oneDay)

        await viewModel.generate()

        let summary = try #require(viewModel.summary)
        let unplaced = summary.compromises.filter { $0.contains("found no place") }
        #expect(unplaced.count <= 2)
        #expect(summary.compromises.count < summary.microCount)
    }

    @Test("recovery days, sizing and unresolved steps are counted per kind, not listed for every micro-cycle")
    func newCompromisesAreGrouped() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        await viewModel.generate()
        var proposal = try #require(viewModel.proposal)
        let d1 = Date(timeIntervalSince1970: 1_800_000_000), d2 = d1.addingTimeInterval(10 * 86400)
        proposal.compromises = [
            .recoveryDaysShort(day: d1, template: "Mixed Interval Runs", neededDays: 2, availableDays: 1),
            .recoveryDaysShort(day: d2, template: "Mixed Interval Runs", neededDays: 2, availableDays: 0),
            .sizingMissedZone(microStart: d1, aimed: .training, reached: .recovery),
            .sizingMissedZone(microStart: d2, aimed: .training, reached: .recovery),
            .sizingMissedZone(microStart: d2, aimed: .race, reached: .training),
            .unresolvedStep(microStart: d1, template: "A", reason: .paceOutsideZone(zone: 4, paceZone: 5)),
            .unresolvedStep(microStart: d2, template: "B", reason: .paceOutsideZone(zone: 4, paceZone: 5)),
            .unresolvedPlanTarget(reason: .noRaceTarget),
        ]

        let lines = PlanProposalSummary(proposal, calendar: Calendar(identifier: .gregorian)).compromises

        #expect(lines.count == 5)
        #expect(lines.contains { $0.hasPrefix("2 workouts have fewer recovery days") })
        #expect(lines.contains { $0.hasPrefix("2 micro-cycles end fresher than aimed") })
        #expect(lines.contains { $0.contains("more tired than aimed") })
        #expect(lines.contains { $0.contains("2 micro-cycles, the first of") && $0.contains("no workout in the library has a zone") })
        #expect(lines.contains { $0.contains("the race has no target pace") })
    }

    @Test("performance tests with no session to take are counted in one line (TRN-59)")
    func untestedAreGrouped() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        await viewModel.generate()
        var proposal = try #require(viewModel.proposal)
        let d1 = Date(timeIntervalSince1970: 1_800_000_000)
        proposal.compromises = [
            .testNotPlaced(microStart: d1, .lthrTest),
            .testNotPlaced(microStart: d1.addingTimeInterval(21 * 86400), .driftRun),
        ]

        let lines = PlanProposalSummary(proposal, calendar: Calendar(identifier: .gregorian)).compromises

        #expect(lines.count == 1)
        #expect(lines.first?.hasPrefix("2 performance tests have no session") == true)
    }

    @Test("each overridden preference has its own message, including fewer special blocks than asked")
    func overriddenPreferencesHaveOwnMessages() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        await viewModel.generate()
        var proposal = try #require(viewModel.proposal)
        proposal.compromises = [
            .overriddenPreference(.includeConditioning),
            .overriddenPreference(.maxWeeklyVolume),
            .overriddenPreference(.maxLongRun),
            .overriddenPreference(.specialBlocks),
        ]

        let lines = PlanProposalSummary(proposal, calendar: Calendar(identifier: .gregorian)).compromises

        #expect(lines.count == 4)
        #expect(lines.contains("Fewer special blocks fit in the plan than you asked for."))
        #expect(!lines.contains("A preference was overridden."))
    }

    @Test("a generator failure is reported inline and leaves no proposal")
    func generatorFailure() async throws {
        let failing: PlanGenerating = { _ in throw PlanGeneratorError.leadTime(.leadTimeTooShort(availableMicros: 2, requiredMicros: 8)) }
        let (_, _, viewModel) = try await loaded([race("Target", in: 20)], generator: failing)

        await viewModel.generate()

        #expect(viewModel.proposal == nil)
        #expect(viewModel.failure?.contains("enough time") == true)
        #expect(!viewModel.isGenerating)
        #expect(await viewModel.commit() == nil)
    }

    @Test("a second generate while one runs is ignored")
    func generateDoubleTap() async throws {
        let (_, _, seed) = try await loaded([race("Target", in: 120)])
        let proposal = try await PlanGenerator.generate(try #require(seed.makeRequest()))
        let gate = Gate()
        let counter = Counter()
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)], generator: { _ in
            await counter.bump()
            await gate.wait()
            return proposal
        })

        let first = Task { await viewModel.generate() }
        while await counter.value == 0 { await Task.yield() }
        #expect(viewModel.isGenerating)
        await viewModel.generate()
        #expect(await counter.value == 1)
        #expect(!viewModel.canAdvance)
        await gate.open()
        await first.value

        #expect(!viewModel.isGenerating)
        #expect(await counter.value == 1)
    }

    @Test("a result generated for earlier choices is not shown for later ones")
    func staleResult() async throws {
        let (_, _, seed) = try await loaded([race("Target", in: 120)])
        let proposal = try await PlanGenerator.generate(try #require(seed.makeRequest()))
        let gate = Gate()
        let counter = Counter()
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)], generator: { _ in
            await counter.bump()
            await gate.wait()
            return proposal
        })

        let running = Task { await viewModel.generate() }
        while await counter.value == 0 { await Task.yield() }
        viewModel.microLength = 14
        await gate.open()
        await running.value

        #expect(viewModel.proposal == nil)
    }

    @Test("commit stores a draft, not an active plan, and a second commit does nothing")
    func commitsDraft() async throws {
        let (store, model, viewModel) = try await loaded([race("Target", in: 120)])
        await viewModel.generate()
        let before = model.trainingPlans.count

        let plan = try #require(await viewModel.commit())

        #expect(plan.status == .draft)
        #expect(plan.name == "Target plan")
        #expect(model.trainingPlans.count == before + 1)
        #expect(model.activeTrainingPlan == nil)
        let stored = try await store.plans(in: Date.distantPast...Date.distantFuture).filter { $0.planID == plan.id }
        #expect(stored.count == viewModel.proposal?.candidate.plannedActivities.count)
        #expect(await viewModel.commit() == nil)
        #expect(model.trainingPlans.count == before + 1)
        #expect(viewModel.committedPlan?.id == plan.id)
    }

    @Test("a typed name is used and a blank one falls back to the race")
    func planName() async throws {
        let (_, _, viewModel) = try await loaded([race("Target", in: 120)])
        viewModel.name = "  Spring build  "
        await viewModel.generate()

        let plan = try #require(await viewModel.commit())

        #expect(plan.name == "Spring build")
    }

    @Test("a commit that fails is reported inline and can be tried again")
    func commitFailure() async throws {
        let (_, model) = try await makeModel(trainingPlans: false)
        let seed = makeViewModel(model)
        seed.peak = PeakVolumeDraft(measure: .duration, text: "10")
        try await model.stores.raceStore.upsert([race("Target", in: 120)])
        await seed.load()
        await seed.generate()
        #expect(seed.proposal != nil)

        #expect(await seed.commit() == nil)

        #expect(seed.failure?.hasPrefix("Couldn't save the plan") == true)
        #expect(seed.committedPlan == nil)
        #expect(!seed.isCommitting)
    }

    @Test("generate without the earlier steps complete reports the first problem")
    func generateNeedsSteps() async throws {
        let (_, model) = try await makeModel()
        let viewModel = makeViewModel(model)

        await viewModel.generate()

        #expect(viewModel.failure != nil)
        #expect(viewModel.proposal == nil)
    }
}

private actor Counter {
    private(set) var value = 0
    func bump() { value += 1 }
}

private actor Gate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }
    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}

@MainActor
@Suite("CreatePlanViewModel performance tests (TRN-59)")
struct CreatePlanPerformanceTestTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeViewModel(trail: Bool) async throws -> CreatePlanViewModel {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store, cycleStore: store, raceStore: store, athleteStore: store
        )
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .init(identifier: "UTC")!
        let day = try #require(calendar.date(byAdding: .day, value: 100, to: calendar.startOfDay(for: now)))
        try await store.upsert([Race(name: "Race", date: day, priority: .primary, distanceMeters: 30_000, isTrail: trail)])
        let model = TrainingModel(stores: stores, athlete: athlete)
        let now = now
        let viewModel = CreatePlanViewModel(model: model, now: { now })
        viewModel.peak = PeakVolumeDraft(measure: .duration, text: "10")
        var availability = RunAvailability()
        for weekday in [Weekday.tuesday, .thursday, .sunday] { availability[weekday] = [.morning] }
        viewModel.setAvailability(availability)
        await viewModel.load()
        return viewModel
    }

    @Test("the plan asks for tests unless switched off, and for the max heart rate test only when chosen")
    func request() async throws {
        let viewModel = try await makeViewModel(trail: false)
        #expect(try #require(viewModel.makeRequest()).performanceTests == PerformanceTestOptions())

        viewModel.includesMaxHeartRateTest = true
        #expect(try #require(viewModel.makeRequest()).performanceTests == PerformanceTestOptions(includesMaxHeartRateTest: true))

        viewModel.includesTests = false
        #expect(try #require(viewModel.makeRequest()).performanceTests == nil)
    }

    @Test("changing the tests hides the proposal made for the earlier choice")
    func proposalFollowsTheChoice() async throws {
        let viewModel = try await makeViewModel(trail: false)
        let inputs = viewModel.currentInputs
        viewModel.includesTests = false
        #expect(viewModel.currentInputs != inputs)
    }

    @Test("the description follows the target race's distance and trail setting")
    func description() async throws {
        let road = try #require(try await makeViewModel(trail: false).testsDescription)
        #expect(!road.contains("Climb time trial") && road.contains("60-minute drift run"))
        let trail = try #require(try await makeViewModel(trail: true).testsDescription)
        #expect(trail.hasPrefix("Climb time trial and ") && trail.contains(" in turn, with a 60-minute drift run"))
    }
}
