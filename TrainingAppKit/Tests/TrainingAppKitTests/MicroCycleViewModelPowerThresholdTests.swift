import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

/// IOS-187: an import writes the threshold power the recent runs call for.
@MainActor
@Suite("MicroCycleViewModel power threshold update")
struct MicroCycleViewModelPowerThresholdTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func athlete(history: [PowerThresholdSettings] = []) -> AthleteProfile {
        var profile = AthleteProfile.fixture(timeZoneIdentifier: "UTC", restingHeartRateBPM: 50, maxHeartRateBPM: 190)
        profile.heartRateZoneHistory = [
            HeartRateZoneSettings(
                effectiveDate: .distantPast, restingHeartRateBPM: 50, maxHeartRateBPM: 190,
                lactateThresholdHeartRateBPM: 170)
        ]
        profile.powerThresholdHistory = history
        return profile
    }

    /// A run with a 10 minute warm-up and five 5 minute levels on the line watts = 3 × bpm − 230 (280 W at 170 bpm),
    /// none reaching the threshold heart rate.
    private func run(daysAgo: Double) -> Activity {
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
                if second % 5 == 0 {
                    activity.powerSamples = (activity.powerSamples ?? []) + [PowerSample(time: time, watts: 3 * level.bpm - 230)]
                }
            }
            offset += level.seconds
        }
        return activity
    }

    private func makeViewModel(history: [PowerThresholdSettings] = []) async throws -> (MicroCycleViewModel, TrainingModel) {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store
        )
        try await store.upsert([run(daysAgo: 1), run(daysAgo: 8)])
        let model = TrainingModel(stores: stores, athlete: athlete(history: history))
        return (MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: now), model)
    }

    @Test("an import with steady estimates writes the first threshold, once")
    func writesFirst() async throws {
        let (viewModel, model) = try await makeViewModel()

        await viewModel.refresh(asOf: now)

        let entry = try #require(model.athlete.powerThresholdHistory.first)
        #expect(entry.source == .estimate && entry.sport == .running && entry.powerSource == .appleWatch)
        #expect(abs(entry.thresholdWatts - 280) < 20)
        await viewModel.refresh(asOf: now)
        #expect(model.athlete.powerThresholdHistory.count == 1)
    }

    @Test("a fresh test in effect is left alone")
    func keepsFreshTest() async throws {
        let test = PowerThresholdSettings(
            effectiveDate: now.addingTimeInterval(-30 * 86_400), sport: .running, powerSource: .appleWatch,
            thresholdWatts: 220, source: .test(measuredOn: now.addingTimeInterval(-30 * 86_400)))
        let (viewModel, model) = try await makeViewModel(history: [test])

        #expect(await viewModel.updatePowerThresholdsIfDue(asOf: now) == false)
        #expect(model.athlete.powerThresholdHistory == [test])
    }
}
