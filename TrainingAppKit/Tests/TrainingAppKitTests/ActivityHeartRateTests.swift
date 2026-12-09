import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("ActivityHeartRate")
struct ActivityHeartRateTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    /// One reading every 10 s from the given bpm values.
    private func activity(_ bpms: [Double], gapAfter: Int? = nil) -> Activity {
        var time = 0.0
        let samples = bpms.enumerated().map { index, bpm -> HeartRateSample in
            defer { time += (index == gapAfter ? 120 : 10) }
            return HeartRateSample(time: start.addingTimeInterval(time), bpm: bpm)
        }
        return Activity(source: .manual, sport: .running, start: start, duration: time, heartRate: samples)
    }

    private func make(_ activity: Activity, athlete: AthleteProfile) -> ActivityHeartRate? {
        ActivityHeartRate.make(
            activity: activity, athlete: athlete, chartData: ActivityChartData.make(for: activity, workout: nil),
            averageBPM: 150, maximumBPM: 180)
    }

    private let athlete = AthleteProfile.fixture(restingHeartRateBPM: 50, maxHeartRateBPM: 190)

    @Test("each point carries the zone of its bpm, and runs split where the zone changes")
    func runsSplitAtZoneChange() throws {
        let heartRate = try #require(make(activity([100, 100, 100, 180, 180, 180]), athlete: athlete))
        let zones = heartRate.points.map(\.zone)
        #expect(zones.first != zones.last)
        #expect(heartRate.runs.count == 2)
        // The runs share the reading at the change, so the coloured line has no gap.
        #expect(heartRate.runs[0].points.last == heartRate.runs[1].points.first)
        #expect(heartRate.runs.map(\.zone) == [zones.first!, zones.last!])
    }

    @Test("a steady heart rate is one run")
    func steadyIsOneRun() throws {
        let heartRate = try #require(make(activity([150, 150, 150, 150]), athlete: athlete))
        #expect(heartRate.runs.count == 1)
        #expect(heartRate.runs[0].points.count == 4)
    }

    @Test("a pause breaks the line even within one zone")
    func pauseBreaksRun() throws {
        let heartRate = try #require(make(activity([150, 150, 150, 150, 150, 150], gapAfter: 2), athlete: athlete))
        #expect(heartRate.runs.count == 2)
    }

    @Test("a reading alone between two pauses is a run of one point, not dropped")
    func loneReading() throws {
        // Readings every 10 s, then a pause, one reading alone, another pause, and more readings.
        let samples = [0.0, 10, 20, 30, 400, 800, 810, 820].map { HeartRateSample(time: start.addingTimeInterval($0), bpm: 150) }
        let lone = Activity(source: .manual, sport: .running, start: start, duration: 820, heartRate: samples)
        let heartRate = try #require(make(lone, athlete: athlete))
        #expect(heartRate.runs.map(\.points.count) == [4, 1, 3])
        #expect(heartRate.runs.map(\.id) == [0, 1, 2])
    }

    @Test("a zone change right after a pause starts a run in the new zone")
    func zoneChangeAfterPause() throws {
        let heartRate = try #require(make(activity([100, 100, 100, 180, 180, 180], gapAfter: 2), athlete: athlete))
        #expect(heartRate.runs.count == 2)
        #expect(heartRate.runs[0].zone != heartRate.runs[1].zone)
        #expect(heartRate.runs.allSatisfy { run in run.points.allSatisfy { $0.zone == run.zone } })
    }

    @Test("the zones are those in effect when the activity started, not today's")
    func zonesAsOfStart() throws {
        let old = activity([150, 150, 150, 150])
        let before = try #require(make(old, athlete: athlete))
        // A later change of the maximum moves every zone up; the old activity keeps its zone.
        let later = athlete.recordingHeartRateSettings(HeartRateZoneSettings(
            effectiveDate: start.addingTimeInterval(30 * 86400), restingHeartRateBPM: 50, maxHeartRateBPM: 220))
        let after = try #require(make(old, athlete: later))
        #expect(before.points.map(\.zone) == after.points.map(\.zone))
        #expect(before.points.allSatisfy { $0.zone != nil })
    }

    @Test("without zone settings the points have no zone and the line is one neutral run")
    func withoutZones() throws {
        let bare = AthleteProfile.fixture()
        let heartRate = try #require(make(activity([100, 180, 100, 180]), athlete: bare))
        #expect(heartRate.points.allSatisfy { $0.zone == nil })
        #expect(heartRate.runs.count == 1)
    }

    @Test("fewer than two readings give no heart rate")
    func tooFewReadings() {
        #expect(make(activity([150]), athlete: athlete) == nil)
        #expect(make(activity([]), athlete: athlete) == nil)
    }

    @Test("the nearest point to a moment is found")
    func nearest() throws {
        let heartRate = try #require(make(activity([100, 110, 120, 130]), athlete: athlete))
        #expect(heartRate.nearestPoint(to: 11)?.bpm == heartRate.points.min { abs($0.elapsed - 11) < abs($1.elapsed - 11) }?.bpm)
        #expect(heartRate.nearestPoint(to: -50)?.elapsed == heartRate.points.first?.elapsed)
    }

    @Test("the detail view model supplies the card and a histogram in the start-date zones")
    func viewModel() throws {
        let viewModel = ActivityDetailViewModel(activity: activity([150, 150, 150, 150]), athlete: athlete)
        #expect(viewModel.heartRate != nil)
        #expect(viewModel.heartRateHistogram.zoneBoundariesBPM?.count == 6)
        #expect(ActivityDetailViewModel(activity: Activity(source: .manual, sport: .running, start: start, duration: 60), athlete: athlete).heartRate == nil)
    }

    @Test("the axis range pads the readings to multiples of 10, and a flat recording is still 10 tall")
    func yDomain() throws {
        let varied = try #require(make(activity([112, 130, 171]), athlete: athlete))
        #expect(varied.yDomain == 100...180)
        let flat = try #require(make(activity([150, 150, 150]), athlete: athlete))
        #expect(flat.yDomain == 140...160)
    }

    @Test("zone text")
    func zoneText() {
        #expect(ActivityHeartRate.zoneText(nil) == "No zones set")
        #expect(ActivityHeartRate.zoneText(0) == "Below Zone 1")
        #expect(ActivityHeartRate.zoneText(3) == "Zone 3 · Tempo")
    }
}
