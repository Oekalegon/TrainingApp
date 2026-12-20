import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

/// IOS-189: the Grade Curve screen's data, and the weekly fit that follows an import.
@MainActor
@Suite("Grade curve")
struct GradeCurveViewModelTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)
    private let week: TimeInterval = 7 * 86_400

    private func record(
        weeksAgo: Double, up: Double, down: Double = 1, better: Bool = true, uphillSeconds: TimeInterval = 3_000,
        downhillSeconds: TimeInterval = 2_000
    ) -> GradeCostFitRecord {
        GradeCostFitRecord(
            date: now.addingTimeInterval(-weeksAgo * week), uphillScale: up, downhillScale: down, riseSeconds: 38.4,
            fallSeconds: 64.6, uphillSeconds: uphillSeconds, downhillSeconds: downhillSeconds, runCount: 18, isBetter: better)
    }

    private func makeModel(fits: [GradeCostFitRecord] = [], store: InMemoryStore = InMemoryStore()) -> TrainingModel {
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store)
        var athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        athlete.gradeCostFits = fits
        return TrainingModel(stores: stores, athlete: athlete)
    }

    @Test("without a fit the screen says what a first fit needs")
    func noFit() {
        let viewModel = GradeCurveViewModel(model: makeModel())
        #expect(viewModel.status(asOf: now) == .noFit)
        #expect(viewModel.latest == nil && viewModel.fits.isEmpty)
        #expect(viewModel.statusText(asOf: now).contains("at least 4 runs"))
    }

    @Test("a fit with too little steep ground says so, rather than that the standard curve is as good")
    func needsSteepGround() {
        let little = GradeCurveViewModel(model: makeModel(fits: [record(weeksAgo: 0, up: 1, better: false, uphillSeconds: 600, downhillSeconds: 300)]))
        #expect(little.statusText(asOf: now).contains("Not enough time on steep ground"))
        let enough = GradeCurveViewModel(model: makeModel(fits: [record(weeksAgo: 0, up: 1, better: false)]))
        #expect(enough.statusText(asOf: now).contains("about as well"))
        #expect(GradeCurveViewModel.spokenLagText(record(weeksAgo: 0, up: 1)) == "38 seconds rising, 65 seconds falling")
    }

    @Test("a fit that ended at the edge of the scale range says so, rather than 'about as well'")
    func atLimit() {
        let model = GradeCurveViewModel(model: makeModel(fits: [record(weeksAgo: 0, up: 1.2, better: false)]))
        #expect(model.statusText(asOf: now).contains("edge of the range"))
        #expect(!model.statusText(asOf: now).contains("about as well"))
    }

    @Test("one good fit waits for a second; two agreeing ones start the personal curve on the second's day")
    func statuses() {
        let one = GradeCurveViewModel(model: makeModel(fits: [record(weeksAgo: 0, up: 1.1)]))
        #expect(one.status(asOf: now) == .standard(latestIsBetter: true))
        #expect(one.statusText(asOf: now).contains("next week's fit"))

        let notBetter = GradeCurveViewModel(model: makeModel(fits: [record(weeksAgo: 0, up: 1, better: false)]))
        #expect(notBetter.status(asOf: now) == .standard(latestIsBetter: false))

        let two = GradeCurveViewModel(model: makeModel(fits: [record(weeksAgo: 1, up: 1.1), record(weeksAgo: 0, up: 1.12)]))
        #expect(two.status(asOf: now) == .personal(since: now))
        #expect(two.status(asOf: now.addingTimeInterval(-86_400)) == .standard(latestIsBetter: true))
        #expect(abs(two.current(asOf: now).uphillScale - 1.11) < 1e-9)
    }

    @Test("after two fits that were not better the standard curve is back")
    func reverts() {
        let fits = [
            record(weeksAgo: 3, up: 1.1), record(weeksAgo: 2, up: 1.1),
            record(weeksAgo: 1, up: 1, better: false), record(weeksAgo: 0, up: 1, better: false),
        ]
        let viewModel = GradeCurveViewModel(model: makeModel(fits: fits))
        #expect(viewModel.status(asOf: now) == .standard(latestIsBetter: false))
        #expect(viewModel.current(asOf: now) == PersonalGradeCostModel())
    }

    @Test("the comparison graph has both curves over the whole grade range, equal until a curve takes effect")
    func curves() {
        let standard = GradeCurveViewModel(model: makeModel(fits: [record(weeksAgo: 0, up: 1.1)])).curves(asOf: now)
        #expect(standard.standard.count == 46 && standard.personal.count == 46)
        #expect(abs(standard.standard.first!.x + 15) < 1e-9 && abs(standard.standard.last!.x - 30) < 1e-9)
        #expect(standard.standard == standard.personal)

        let fits = [record(weeksAgo: 1, up: 1.2), record(weeksAgo: 0, up: 1.2)]
        let own = GradeCurveViewModel(model: makeModel(fits: fits)).curves(asOf: now)
        let at10 = { (points: [GradeCurveViewModel.Point]) in points.first { abs($0.x - 10) < 1e-9 }!.value }
        #expect(at10(own.personal) > at10(own.standard))
        #expect(abs(at10(own.personal) - 1) < abs(at10(own.standard) - 1) * 1.2 + 1e-9)
        #expect(own.personal.first { abs($0.x) < 1e-9 }?.value == 1)
    }

    @Test("the scale graphs have a point per fit, oldest first")
    func scales() {
        let viewModel = GradeCurveViewModel(
            model: makeModel(fits: [record(weeksAgo: 0, up: 1.1, down: 0.9), record(weeksAgo: 2, up: 1.05, down: 0.95)]))
        #expect(viewModel.uphillScales.map(\.value) == [1.05, 1.1])
        #expect(viewModel.downhillScales.map(\.value) == [0.95, 0.9])
        // The numbers follow the locale (a comma in some), so the expectation is built the same way.
        let from = 1.05.formatted(.number.precision(.fractionLength(2))), to = 1.1.formatted(.number.precision(.fractionLength(2)))
        #expect(GradeCurveViewModel.scaleSummary("Uphill scale", viewModel.uphillScales) == "Uphill scale: from \(from) to \(to) over 2 weeks")
        #expect(GradeCurveViewModel.scaleSummary("Uphill scale", []) == "Uphill scale: no data")
    }

    @Test("a scale is written as the percentage it changes the standard curve by, and steep time against 30 minutes")
    func texts() {
        #expect(GradeCurveViewModel.scaleText(1.084) == "+8 %")
        #expect(GradeCurveViewModel.scaleText(0.95) == "−5 %")
        #expect(GradeCurveViewModel.scaleText(1.002) == "0 %")
        #expect(GradeCurveViewModel.hasEnoughSteepTime(1_800) && !GradeCurveViewModel.hasEnoughSteepTime(1_799))
        #expect(GradeCurveViewModel.minutesText(1_230) == "21 min")
        #expect(GradeCurveViewModel.lagText(record(weeksAgo: 0, up: 1)) == "38 s rising, 65 s falling")
    }

    @Test("the held-back errors are written own against standard, with how much lower, and are absent on an older fit")
    func errorTexts() {
        func fit(own: Double?, standard: Double?) -> GradeCostFitRecord {
            var fit = record(weeksAgo: 0, up: 1)
            fit.personalError = own
            fit.standardError = standard
            return fit
        }
        let one = 4.0.formatted(.number.precision(.fractionLength(1)))
        let two = 5.0.formatted(.number.precision(.fractionLength(1)))
        #expect(GradeCurveViewModel.errorText(fit(own: 4, standard: 5)) == "\(one) bpm against \(two) bpm, 20 % lower")
        #expect(GradeCurveViewModel.errorText(fit(own: 4, standard: 5), spoken: true) == "\(one) beats per minute against \(two) beats per minute, 20 % lower")
        #expect(GradeCurveViewModel.errorText(fit(own: 5, standard: 5)) == "\(two) bpm against \(two) bpm, no different")
        #expect(GradeCurveViewModel.errorText(fit(own: 5.2, standard: 5))?.hasSuffix("4 % higher") == true)
        #expect(GradeCurveViewModel.errorText(fit(own: nil, standard: nil)) == nil)
    }

    // MARK: The weekly fit after an import

    /// A 12-minute run over rolling ground, with heart rate, one reading every 5 s.
    private func rolling(daysAgo: Double) -> Activity {
        let start = now.addingTimeInterval(-daysAgo * 86_400)
        var activity = Activity(source: .healthKit(UUID()), sport: .running, start: start, duration: 720)
        var altitude = 20.0
        for second in stride(from: 0, through: 720, by: 5) {
            let time = start.addingTimeInterval(Double(second))
            let grade = [0.0, 0.06, 0.0, -0.06][(second / 90) % 4]
            altitude += grade * 15
            activity.speed.append(SpeedSample(time: time, metersPerSecond: 3))
            activity.elevationSamples = (activity.elevationSamples ?? []) + [ElevationSample(time: time, meters: altitude)]
            activity.heartRate.append(HeartRateSample(time: time, bpm: 145 + 100 * grade + Double(second) / 60))
        }
        return activity
    }

    @Test("an import's weekly fit is recorded once, and the screen follows it")
    func weeklyFit() async throws {
        let store = InMemoryStore()
        try await store.upsert((1...5).map { rolling(daysAgo: Double($0) * 3) })
        let model = makeModel(store: store)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: now)
        let screen = GradeCurveViewModel(model: model)
        #expect(screen.status(asOf: now) == .noFit)

        #expect(await viewModel.updateGradeCostFitIfDue(asOf: now))

        #expect(screen.fits.count == 1 && screen.latest?.runCount == 5)
        #expect(await viewModel.updateGradeCostFitIfDue(asOf: now) == false)
        #expect(screen.fits.count == 1)
    }

    @Test("a refresh starts the weekly fit without waiting for it")
    func refreshStartsFit() async throws {
        let store = InMemoryStore()
        try await store.upsert((1...5).map { rolling(daysAgo: Double($0) * 3) })
        let model = makeModel(store: store)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: now)

        await viewModel.refresh(asOf: now)

        // The fit runs in a task of its own: give it time to finish.
        for _ in 0..<500 where model.athlete.gradeCostFits.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.athlete.gradeCostFits.count == 1)
    }

    @Test("a fit that can't be saved is logged and changes nothing")
    func saveFails() async throws {
        let store = InMemoryStore()
        try await store.upsert((1...5).map { rolling(daysAgo: Double($0) * 3) })
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: FailingAthleteSaveStore())
        let model = TrainingModel(stores: stores, athlete: AthleteProfile.fixture(timeZoneIdentifier: "UTC"))
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: now)

        #expect(await viewModel.updateGradeCostFitIfDue(asOf: now) == false)
        #expect(model.athlete.gradeCostFits.isEmpty)
    }

    @Test("with too few runs no fit is recorded")
    func tooFewRuns() async throws {
        let store = InMemoryStore()
        try await store.upsert((1...2).map { rolling(daysAgo: Double($0) * 3) })
        let model = makeModel(store: store)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: now)

        #expect(await viewModel.updateGradeCostFitIfDue(asOf: now) == false)
        #expect(model.athlete.gradeCostFits.isEmpty)
    }
}
