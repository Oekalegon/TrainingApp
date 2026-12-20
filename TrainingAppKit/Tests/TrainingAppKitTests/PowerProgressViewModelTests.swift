import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

/// IOS-188: the Power Progress graphs' data.
@MainActor
@Suite("PowerProgressViewModel")
struct PowerProgressViewModelTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    /// A run with a 10 minute warm-up and five 5 minute levels on the line watts = 3 × bpm − 230, at 3 m/s.
    private func run(daysAgo: Double, speedPerBPM: Double = 0) -> Activity {
        let start = now.addingTimeInterval(-daysAgo * 86_400)
        var activity = Activity(source: .healthKit(UUID()), sport: .running, start: start, duration: 2_100)
        activity.powerSource = .appleWatch
        var levels: [(seconds: Int, bpm: Double)] = [(600, 100)]
        levels += [110, 125, 140, 155, 168].map { (300, Double($0)) }
        var offset = 0
        for level in levels {
            for second in 0..<level.seconds {
                let time = start.addingTimeInterval(Double(offset + second))
                activity.heartRate.append(HeartRateSample(time: time, bpm: level.bpm))
                activity.speed.append(SpeedSample(time: time, metersPerSecond: 3 + speedPerBPM * (level.bpm - 140)))
                if second % 5 == 0 {
                    activity.powerSamples = (activity.powerSamples ?? []) + [PowerSample(time: time, watts: 3 * level.bpm - 230)]
                }
            }
            offset += level.seconds
        }
        return activity
    }

    private func makeViewModel(
        activities: [Activity], bodyMass: Double? = nil, bodyMassHistory: [BodyMassReading] = []
    ) async throws -> PowerProgressViewModel {
        var athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC", restingHeartRateBPM: 50, maxHeartRateBPM: 190)
        if let bodyMass { athlete.bodyMassHistory = [BodyMassReading(date: now.addingTimeInterval(-90 * 86_400), kilograms: bodyMass)] }
        if !bodyMassHistory.isEmpty { athlete.bodyMassHistory = bodyMassHistory }
        athlete.heartRateZoneHistory = [
            HeartRateZoneSettings(
                effectiveDate: .distantPast, restingHeartRateBPM: 50, maxHeartRateBPM: 190,
                lactateThresholdHeartRateBPM: 170)
        ]
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store
        )
        try await store.upsert(activities)
        return PowerProgressViewModel(model: TrainingModel(stores: stores, athlete: athlete))
    }

    @Test("a week of runs gives a point on each graph, and the weeks before them none")
    func points() async throws {
        let viewModel = try await makeViewModel(activities: [run(daysAgo: 1), run(daysAgo: 8)])

        await viewModel.load(asOf: now)

        #expect(viewModel.hasData)
        #expect(viewModel.threshold.count == 2)
        #expect(viewModel.threshold.last?.date == now)
        #expect(viewModel.aerobic.count == 2)
        #expect(viewModel.economy.last.map { $0.value > 0 } == true)
        #expect(viewModel.economy.count == 2)
    }

    @Test("the aerobic pace is in seconds per kilometre, and the aerobic and economy lines have per-kilogram versions (IOS-189)")
    func easyEffort() async throws {
        let viewModel = try await makeViewModel(
            activities: [run(daysAgo: 1, speedPerBPM: 0.02), run(daysAgo: 8, speedPerBPM: 0.02)], bodyMass: 70)
        await viewModel.load(asOf: now)
        #expect(viewModel.aerobicPace.count == 2)
        // 3 m/s at 140 bpm, +0.02 m/s per bpm; the top of zone 2 is somewhere between 110 and 168 bpm.
        let pace = try #require(viewModel.aerobicPace.last).value
        #expect(pace > 1_000 / 4.4 && pace < 1_000 / 2.2)
        let aerobic = try #require(viewModel.aerobic.last).value
        #expect(abs(try #require(viewModel.aerobicPerKilogram.last).value - aerobic / 70) < 1e-9)
        let economy = try #require(viewModel.economy.last).value
        #expect(abs(try #require(viewModel.economyPerKilogram.last).value - economy / 70) < 1e-9)
        // Without a body mass there is no per-kilogram line, but the speed one stays.
        let light = try await makeViewModel(activities: [run(daysAgo: 1, speedPerBPM: 0.02)])
        await light.load(asOf: now)
        #expect(light.aerobicPerKilogram.isEmpty && light.economyPerKilogram.isEmpty && !light.aerobicPace.isEmpty)
    }

    @Test("the best 5 km and 10 km are paces in seconds per kilometre, for running only (IOS-189)")
    func bestEfforts() async throws {
        // 3 m/s for the whole run: 5 km takes 1,667 s and 10 km 3,333 s, a pace of 333 s/km.
        let viewModel = try await makeViewModel(activities: [run(daysAgo: 1), run(daysAgo: 8)], bodyMass: 70)
        await viewModel.load(asOf: now)
        // The runs are 35 minutes at 3 m/s, 6.3 km: a 5 km stretch fits, a 10 km one doesn't.
        #expect(viewModel.bestTenKilometers.isEmpty)
        #expect(abs(try #require(viewModel.bestFiveKilometers.last).value - 1_000 / 3) < 1)
        let long = try await makeViewModel(activities: [longRun(daysAgo: 3)])
        await long.load(asOf: now)
        #expect(abs(try #require(long.bestTenKilometers.last).value - 1_000 / 3) < 1)
        #expect(abs(try #require(long.bestFiveKilometers.last).value - 1_000 / 3) < 1)
        long.sport = .cycling
        await long.load(asOf: now)
        #expect(long.bestFiveKilometers.isEmpty && long.bestTenKilometers.isEmpty)
        let summary = PowerProgressViewModel.paceSummary(
            "Best 10 km pace", long.bestTenKilometers, measure: ActivityPaceMeasure(sport: .running, system: .metric)!)
        #expect(summary == "Best 10 km pace: no data")
    }

    /// A run of 4,000 s at 3 m/s with power, so it counts for the power graphs too.
    private func longRun(daysAgo: Double) -> Activity {
        var activity = run(daysAgo: daysAgo)
        let start = activity.start
        activity.duration = 4_000
        activity.speed = (0...800).map { SpeedSample(time: start.addingTimeInterval(Double($0) * 5), metersPerSecond: 3) }
        return activity
    }

    @Test("a graph's range pads its values, also a single or a flat one and the negative values of a pace graph (IOS-189)")
    func domain() {
        func points(_ values: [Double]) -> [PowerProgressViewModel.Point] {
            values.enumerated().map { PowerProgressViewModel.Point(date: now.addingTimeInterval(Double($0.offset) * 86_400), value: $0.element) }
        }
        let spread = PowerProgressViewModel.domain(points([240, 260]))
        #expect(abs(spread.lowerBound - 234.8) < 1e-9 && abs(spread.upperBound - 265.2) < 1e-9)
        for values in [[-333.0], [-333.0, -333.0], [250.0]] {
            let range = PowerProgressViewModel.domain(points(values))
            #expect(range.lowerBound < values[0] && range.upperBound > values[0])
        }
        let pace = PowerProgressViewModel.domain(points([-360, -330]))
        #expect(pace.lowerBound < -360 && pace.upperBound > -330)
        #expect(PowerProgressViewModel.domain([]) == 0...1)
    }

    @Test("the threshold per kilogram divides each week's threshold by the mass on its day, and is empty without a mass (IOS-188)")
    func perKilogram() async throws {
        let withMass = try await makeViewModel(activities: [run(daysAgo: 1), run(daysAgo: 8)], bodyMass: 70)
        await withMass.load(asOf: now)
        let last = try #require(withMass.thresholdPerKilogram.last)
        #expect(abs(last.value - (try #require(withMass.threshold.last).value) / 70) < 0.0001)
        #expect(withMass.thresholdPerKilogram.count == withMass.threshold.count)

        let without = try await makeViewModel(activities: [run(daysAgo: 1), run(daysAgo: 8)])
        await without.load(asOf: now)
        #expect(without.thresholdPerKilogram.isEmpty && without.hasData)
        #expect(without.lacksBodyMass && !withMass.lacksBodyMass)
    }

    @Test("each week uses the body mass of its own day (IOS-188)")
    func perKilogramFollowsMass() async throws {
        let history = [
            BodyMassReading(date: now.addingTimeInterval(-100 * 86_400), kilograms: 80),
            BodyMassReading(date: now.addingTimeInterval(-3 * 86_400), kilograms: 70),
        ]
        let viewModel = try await makeViewModel(
            activities: [run(daysAgo: 1), run(daysAgo: 8)], bodyMassHistory: history)
        await viewModel.load(asOf: now)
        let perKilogram = viewModel.thresholdPerKilogram
        let thresholds = viewModel.threshold
        #expect(perKilogram.count >= 2)
        let last = try #require(perKilogram.last), first = try #require(perKilogram.first)
        let lastWatts = try #require(thresholds.first { $0.date == last.date }).value
        let firstWatts = try #require(thresholds.first { $0.date == first.date }).value
        #expect(abs(last.value - lastWatts / 70) < 0.0001, "the last week is after the 70 kg reading")
        #expect(abs(first.value - firstWatts / 80) < 0.0001, "an earlier week is before it")
    }

    @Test("without runs there is no data and no failure")
    func empty() async throws {
        let viewModel = try await makeViewModel(activities: [])

        await viewModel.load(asOf: now)

        #expect(!viewModel.hasData && !viewModel.loadFailed && !viewModel.isLoading)
    }

    @Test("a sport change moves the source to one that fits it, and cycling has no economy graph")
    func sportChange() async throws {
        let viewModel = try await makeViewModel(activities: [run(daysAgo: 1)])
        #expect(viewModel.sources == [.appleWatch, .stryd])
        viewModel.source = .stryd

        viewModel.sport = .cycling

        #expect(viewModel.source == .powerMeter && viewModel.sources == [.powerMeter])
        #expect(viewModel.economy.isEmpty)
        viewModel.sport = .running
        #expect(viewModel.source == .appleWatch)
    }

    @Test("another power source's runs are not shown")
    func otherSource() async throws {
        let viewModel = try await makeViewModel(activities: [run(daysAgo: 1), run(daysAgo: 8)])
        viewModel.source = .stryd

        await viewModel.load(asOf: now)

        // The power graphs are of the source; the best paces are of the runs, whatever watch measured their power.
        #expect(viewModel.threshold.isEmpty && viewModel.aerobic.isEmpty && viewModel.economy.isEmpty)
        #expect(viewModel.aerobicPace.isEmpty)
    }

    @Test("the spoken summary gives the start, the end and the number of weeks")
    func summary() {
        let points = [
            PowerProgressViewModel.Point(date: now, value: 248),
            PowerProgressViewModel.Point(date: now.addingTimeInterval(7 * 86_400), value: 255),
        ]
        #expect(PowerProgressViewModel.summary("Threshold power", points, unit: "watts")
            == "Threshold power: from 248 to 255 watts over 2 weeks")
        #expect(PowerProgressViewModel.summary("Threshold power", [points[0]], unit: "watts") == "Threshold power: 248 watts")
        #expect(PowerProgressViewModel.summary("Threshold power", [], unit: "watts") == "Threshold power: no data")
    }
}
