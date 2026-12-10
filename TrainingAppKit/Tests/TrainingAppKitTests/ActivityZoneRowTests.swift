import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("ActivityZoneRow")
struct ActivityZoneRowTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)
    private let athlete = AthleteProfile.fixture(restingHeartRateBPM: 50, maxHeartRateBPM: 190)

    private func viewModel(_ bpms: [Double]) -> ActivityDetailViewModel {
        let samples = bpms.enumerated().map {
            HeartRateSample(time: start.addingTimeInterval(Double($0.offset) * 10), bpm: $0.element)
        }
        let activity = Activity(
            source: .manual, sport: .running, start: start, duration: Double(bpms.count) * 10, heartRate: samples)
        return ActivityDetailViewModel(activity: activity, athlete: athlete)
    }

    @Test("every zone has a row, with ranges that meet and the time from the summary")
    func rowPerZone() throws {
        let viewModel = viewModel([180, 180, 180, 180])
        let rows = viewModel.heartRateZoneRows
        #expect(rows.compactMap(\.zone) == HeartRateZone.allCases)
        #expect(rows.count == 5)
        let ranges = rows.compactMap(\.bpmRange)
        #expect(ranges.count == 5)
        #expect(zip(ranges, ranges.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound })
        #expect(rows.map(\.seconds).reduce(0, +) == viewModel.summary.timeInZone.total)
        #expect(rows.map(\.fraction).reduce(0, +) == 1)
    }

    @Test("time below zone 1 has a row of its own, first, so the shares add up")
    func belowZoneOne() throws {
        let rows = viewModel([90, 90, 90, 180, 180, 180]).heartRateZoneRows
        #expect(rows.map(\.id) == [0, 1, 2, 3, 4, 5])
        let below = try #require(rows.first)
        #expect(below.zone == nil && below.seconds > 0)
        #expect(below.bpmRange?.upperBound == rows[1].bpmRange?.lowerBound)
        #expect(below.rangeText.hasPrefix("< "))
        #expect(abs(rows.map(\.fraction).reduce(0, +) - 1) < 0.0001)
    }

    @Test("a heart rate is written as its zone number and how far through it, cut off at one digit")
    func decimalZone() throws {
        let viewModel = viewModel([150, 150, 150])
        let ranges = viewModel.heartRateZoneRows.compactMap(\.bpmRange)
        let second = ranges[1]
        let width = second.upperBound - second.lowerBound
        let locale = Locale(identifier: "en_US")
        func text(_ bpm: Double) -> String? { viewModel.zoneValueText(bpm: bpm, locale: locale) }
        #expect(text(second.lowerBound) == "2.0")
        #expect(text(second.lowerBound + width / 2) == "2.5")
        #expect(text(second.upperBound - width / 100) == "2.9")
        #expect(text(ranges[4].upperBound + 5) == "5.9")
        #expect(text(ranges[0].lowerBound - 1) == "<1")
        #expect(viewModel.zoneValueText(bpm: second.lowerBound, locale: Locale(identifier: "nl_NL")) == "2,0")
    }

    @Test("without zone settings there are no rows and no zone figure")
    func noZones() {
        let activity = Activity(
            source: .manual, sport: .running, start: start, duration: 30,
            heartRate: [0.0, 10, 20].map { HeartRateSample(time: start.addingTimeInterval($0), bpm: 150) })
        let viewModel = ActivityDetailViewModel(activity: activity, athlete: AthleteProfile.fixture())
        #expect(viewModel.heartRateZoneRows.isEmpty)
        #expect(viewModel.zoneValueText(bpm: 150) == nil)
    }

    @Test("a lactate threshold zone 1 starts at 0, and its range is written as everything under its top")
    func lactateThreshold() throws {
        var athlete = AthleteProfile.fixture(restingHeartRateBPM: 50, maxHeartRateBPM: 190)
        athlete.heartRateZoneHistory = [HeartRateZoneSettings(
            effectiveDate: .distantPast, restingHeartRateBPM: 50, maxHeartRateBPM: 190,
            lactateThresholdHeartRateBPM: 170, zoneMethod: .lactateThreshold)]
        let activity = Activity(
            source: .manual, sport: .running, start: start, duration: 30,
            heartRate: [0.0, 10, 20].map { HeartRateSample(time: start.addingTimeInterval($0), bpm: 130) })
        let rows = ActivityDetailViewModel(activity: activity, athlete: athlete).heartRateZoneRows
        #expect(rows.count == 5)
        let first = try #require(rows.first)
        // 85% of the threshold.
        #expect(abs(try #require(first.bpmRange).upperBound - 144.5) < 0.001)
        #expect(first.isOpenBelow && first.rangeText.hasPrefix("< 14"))
    }

    @Test("no rows without heart rate")
    func noHeartRate() {
        #expect(viewModel([]).heartRateZoneRows.isEmpty)
    }

    @Test("the range is written in whole bpm, a dash without one")
    func rangeText() {
        let row = ActivityZoneRow(zone: .aerobic, bpmRange: 119.6...133.4, seconds: 60, fraction: 0.5)
        #expect(row.rangeText == "120–133 bpm")
        #expect(ActivityZoneRow(zone: .aerobic, bpmRange: nil, seconds: 0, fraction: 0).rangeText == "–")
    }
}
