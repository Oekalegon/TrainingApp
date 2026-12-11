import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("ActivityDetailFigure (IOS-118)")
struct ActivityDetailFigureTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)
    private let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC", restingHeartRateBPM: 50, maxHeartRateBPM: 190)

    private func heartRate(_ bpm: [Double]) -> [HeartRateSample] {
        bpm.enumerated().map { HeartRateSample(time: start.addingTimeInterval(Double($0.offset) * 30), bpm: $0.element) }
    }

    private func figures(_ activity: Activity, _ system: DistanceSystem = .metric) -> [ActivityDetailFigure] {
        ActivityDetailViewModel(activity: activity, athlete: athlete).figures(distanceSystem: system)
    }

    @Test("a run groups time, distance and pace, then load and both heart rates, then ascent and cadence")
    func runOrder() {
        let activity = Activity(
            source: .manual, sport: .running, start: start, duration: 600, distanceMeters: 2000,
            heartRate: heartRate(Array(repeating: 150, count: 20) + [170]),
            elevation: ElevationStats(gainMeters: 42, lossMeters: 40, minMeters: 0, maxMeters: 30),
            cadence: CadenceStats(min: 160, max: 180, mean: 172.4, median: 172)
        )

        let result = figures(activity)

        #expect(result.map(\.kind) == [
            .time, .distance, .pace, .load, .averageHeartRate, .maximumHeartRate, .ascent, .cadence,
        ])
        #expect(result.first { $0.kind == .time }?.value == "10:00")
        #expect(result.first { $0.kind == .distance }?.value == "2 km")
        #expect(result.first { $0.kind == .pace }?.value == "5:00 /km")
        #expect(result.first { $0.kind == .ascent }?.value == "42 m")
        #expect(result.first { $0.kind == .maximumHeartRate }?.value == "170 bpm")
        #expect(result.first { $0.kind == .cadence }?.value == "172 spm")
    }

    @Test("pace follows the distance system")
    func imperialPace() {
        let activity = Activity(source: .manual, sport: .running, start: start, duration: 600, distanceMeters: 1609.344)

        #expect(figures(activity, .imperial).first { $0.kind == .pace }?.value == "10:00 /mi")
    }

    @Test("cycling shows speed, swimming pace per 100 m, rowing per 500 m")
    func paceBySport() {
        let ride = Activity(source: .manual, sport: .cycling, start: start, duration: 3600, distanceMeters: 30000)
        let swim = Activity(source: .manual, sport: .swimming, start: start, duration: 1500, distanceMeters: 1000)
        let row = Activity(source: .manual, sport: .rowing, start: start, duration: 1200, distanceMeters: 5000)

        #expect(figures(ride).first { $0.kind == .speed }?.value == "30.0 km/h")
        #expect(figures(ride).contains { $0.kind == .pace } == false)
        #expect(figures(swim).first { $0.kind == .pace }?.value == "2:30 /100 m")
        #expect(figures(row).first { $0.kind == .pace }?.value == "2:00 /500 m")
    }

    @Test("strength has no distance or pace, and shows how hard it felt with an estimated load")
    func strength() {
        let activity = Activity(source: .manual, sport: .strength, start: start, duration: 1800, perceivedExertion: 6)

        let result = figures(activity)

        #expect(result.map(\.kind) == [.time, .load, .perceivedEffort])
        #expect(result.first { $0.kind == .load }?.isEstimated == true)
        #expect(result.first { $0.kind == .perceivedEffort }?.value == "Moderate 6")
        #expect(result.first { $0.kind == .perceivedEffort }?.effort == 6)
    }

    @Test("leaves out a load that couldn't be computed")
    func noLoad() {
        let activity = Activity(source: .manual, sport: .running, start: start, duration: 1800)

        #expect(figures(activity).map(\.kind) == [.time])
    }

    @Test("an hour or more is written with hours")
    func hours() {
        #expect(ActivityDetailViewModel.timeText(3723) == "1:02:03")
        #expect(ActivityDetailViewModel.timeText(59) == "0:59")
    }

    @Test("a sport changed on the screen decides between pace and speed")
    func sportOverride() {
        let activity = Activity(source: .manual, sport: .running, start: start, duration: 3600, distanceMeters: 30000)
        let model = ActivityDetailViewModel(activity: activity, athlete: athlete)

        let result = model.figures(sport: .cycling, distanceSystem: .metric)

        #expect(result.first { $0.kind == .speed }?.value == "30.0 km/h")
        #expect(result.contains { $0.kind == .pace } == false)
    }

    @Test("imperial speed is in miles an hour")
    func imperialSpeed() {
        let ride = Activity(source: .manual, sport: .cycling, start: start, duration: 3600, distanceMeters: 32186.88)

        #expect(figures(ride, .imperial).first { $0.kind == .speed }?.value == "20.0 mph")
    }

    @Test("no pace from a few metres of drift")
    func driftHasNoPace() {
        let activity = Activity(source: .manual, sport: .running, start: start, duration: 1800, distanceMeters: 40)

        #expect(figures(activity).contains { $0.kind == .pace } == false)
        #expect(figures(activity).contains { $0.kind == .distance })
    }

    @Test("a one-second spike doesn't make the maximum heart rate")
    func maximumIgnoresSpike() {
        var samples = (0..<60).map { HeartRateSample(time: start.addingTimeInterval(Double($0)), bpm: 150) }
        samples[30] = HeartRateSample(time: start.addingTimeInterval(30), bpm: 230)

        let maximum = ActivityDetailViewModel.sustainedMaximum(of: samples)

        #expect(maximum.map { $0 < 160 } == true)
        #expect(ActivityDetailViewModel.sustainedMaximum(of: []) == nil)
    }

    @Test("a heart rate held for the window is the maximum")
    func maximumHeld() {
        let samples = (0..<60).map {
            HeartRateSample(time: start.addingTimeInterval(Double($0)), bpm: (20..<40).contains($0) ? 180 : 150)
        }

        #expect(ActivityDetailViewModel.sustainedMaximum(of: samples) == 180)
    }

    @Test("the header leaves out the sport's name where it is the title")
    func headerSport() {
        let activity = Activity(source: .manual, sport: .running, venue: .outdoor(.road), start: start, duration: 600)
        let plain = ActivityDetailViewModel(activity: activity, athlete: athlete)
        let planned = ActivityDetailViewModel(activity: activity, athlete: athlete, title: "Tempo Run")

        #expect(plain.headerSport(.running, venue: .outdoor(.road)) == Venue.outdoor(.road).displayName)
        #expect(plain.headerSport(.running, venue: nil) == nil)
        #expect(planned.headerSport(.running, venue: .outdoor(.road)) == Sport.running.displayName(venue: .outdoor(.road)))
    }

    @Test("the load footnote says why a load is missing or estimated")
    func loadFootnote() {
        let measured = Activity(
            source: .manual, sport: .running, start: start, duration: 600, heartRate: heartRate(Array(repeating: 150, count: 21)))
        let felt = Activity(source: .manual, sport: .strength, start: start, duration: 1800, perceivedExertion: 6)
        let none = Activity(source: .manual, sport: .running, start: start, duration: 1800)

        #expect(ActivityDetailViewModel(activity: measured, athlete: athlete).loadFootnote == nil)
        #expect(ActivityDetailViewModel(activity: felt, athlete: athlete).loadFootnote?.contains("relative effort") == true)
        #expect(ActivityDetailViewModel(activity: none, athlete: athlete).loadFootnote?.contains("could not") == true)
    }
}
