import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("ActivityPower (IOS-131)")
struct ActivityPowerTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    /// A sample every five seconds from `offset`, one per watt value.
    private func power(_ watts: [Double], from offset: TimeInterval = 0) -> [PowerSample] {
        watts.enumerated().map {
            PowerSample(time: start.addingTimeInterval(offset + Double($0.offset) * 5), watts: $0.element)
        }
    }

    private func activity(_ sport: Sport = .running, power: [PowerSample]?, duration: TimeInterval = 600) -> Activity {
        var activity = Activity(source: .healthKit(UUID()), sport: sport, start: start, duration: duration)
        activity.powerSamples = power
        return activity
    }

    private func makePower(
        activity: Activity, duration: TimeInterval, athlete: AthleteProfile = .fixture(timeZoneIdentifier: "UTC")
    ) -> ActivityPower? {
        ActivityPower.make(activity: activity, duration: duration, athlete: athlete)
    }

    /// An athlete with a running threshold of 250 W (Apple Watch) from before the activity, or no threshold.
    private func athlete(threshold: Double?, sport: Sport = .running, from date: Date? = nil) -> AthleteProfile {
        let base = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        guard let threshold else { return base }
        return base.recordingPowerThreshold(PowerThresholdSettings(
            effectiveDate: date ?? start.addingTimeInterval(-86_400), sport: sport, powerSource: .assumed(for: sport),
            thresholdWatts: threshold))
    }

    @Test("without a threshold the line has no zones and no rows")
    func noZonesWithoutThreshold() throws {
        let result = try #require(makePower(
            activity: activity(power: power([150, 210, 260])), duration: 600, athlete: athlete(threshold: nil)))

        #expect(result.zoneRows.isEmpty)
        #expect(result.zoneCount == 0)
        #expect(result.points.allSatisfy { $0.zone == nil })
        #expect(result.runs.count == 1)
        #expect(result.runs[0].zone == nil)
    }

    @Test("with a threshold the points get a zone and the line is cut where it changes, sharing the point between")
    func runsFollowZones() throws {
        // Threshold 250: zone 1 below 200, zone 2 from 200, zone 3 from 225.
        let samples = power([150, 150, 150, 210, 210, 210, 240, 240])
        let result = try #require(makePower(
            activity: activity(power: samples, duration: 40), duration: 40, athlete: athlete(threshold: 250)))

        #expect(result.runs.map(\.zone) == [1, 2, 3])
        // The next run starts from the last point of the one before, so the colours meet.
        #expect(result.runs[1].points.first == result.runs[0].points.last)
        #expect(result.runs[2].points.first == result.runs[1].points.last)
        #expect(result.zoneCount == 5)
    }

    @Test("a pause breaks the run even within one zone")
    func pauseBreaksRun() throws {
        let samples = power([150, 150, 150], from: 0) + power([150, 150, 150], from: 600)
        let result = try #require(makePower(
            activity: activity(power: samples, duration: 700), duration: 700, athlete: athlete(threshold: 250)))

        #expect(result.runs.count == 2)
        #expect(Set(result.runs.map(\.zone)) == [1])
    }

    @Test("time in zone counts every zone, reached or not, and the shares add up to one")
    func zoneRows() throws {
        let samples = power([150, 150, 210, 240, 300])
        let result = try #require(makePower(
            activity: activity(power: samples, duration: 25), duration: 25, athlete: athlete(threshold: 250)))

        #expect(result.zoneRows.count == 5)
        #expect(result.zoneRows.map(\.seconds) == [10, 5, 5, 0, 5])
        #expect(abs(result.zoneRows.map(\.fraction).reduce(0, +) - 1) < 1e-9)
        #expect(result.zoneRows[0].rangeText == "< 200 W")
        #expect(result.zoneRows[1].rangeText == "200–225 W")
        #expect(result.zoneRows[4].rangeText == "> 288 W")
    }

    @Test("a cycling ride uses the seven zones, and a threshold for another sport doesn't apply")
    func sportsKeepTheirOwnThresholds() throws {
        let samples = power([100, 150, 200, 300])
        let ride = try #require(makePower(
            activity: activity(.cycling, power: samples, duration: 20), duration: 20,
            athlete: athlete(threshold: 200, sport: .cycling)))
        let run = try #require(makePower(
            activity: activity(.running, power: samples, duration: 20), duration: 20,
            athlete: athlete(threshold: 200, sport: .cycling)))

        #expect(ride.zoneCount == 7)
        #expect(run.zoneCount == 0)
    }

    @Test("the zones in effect when the activity started apply, not today's")
    func zonesAsOfStart() throws {
        let later = start.addingTimeInterval(86_400 * 30)
        let profile = athlete(threshold: 200).recordingPowerThreshold(PowerThresholdSettings(
            effectiveDate: later, sport: .running, powerSource: .appleWatch, thresholdWatts: 300))
        let result = try #require(makePower(
            activity: activity(power: power([210, 210, 210])), duration: 600, athlete: profile))

        // 210 W is zone 4 of a 200 W threshold (100 to 115 %), not zone 1 of a 300 W one.
        #expect(result.points.allSatisfy { $0.zone == 4 })
    }

    @Test("no card without two readings")
    func nothing() {
        #expect(makePower(activity: activity(power: nil), duration: 600) == nil)
        #expect(makePower(activity: activity(power: power([250])), duration: 600) == nil)
    }

    @Test("the figures are TrainingKit's, and the axis starts at zero and reaches past the highest point")
    func figuresAndAxis() throws {
        let samples = power(Array(repeating: 240, count: 12) + Array(repeating: 330, count: 12))
        let result = try #require(makePower(activity: activity(power: samples), duration: 600))
        #expect(result.stats == PowerStats(samples: samples))
        #expect(result.duration == 600)
        #expect(result.yDomain == 0...350)
        #expect(result.nearestPoint(to: 100)?.watts == 330)
    }

    @Test("a pause breaks the line into segments")
    func pause() throws {
        let samples = power([200, 210, 220]) + power([230, 240], from: 900)
        let result = try #require(makePower(activity: activity(power: samples, duration: 1_000), duration: 1_000))
        #expect(Set(result.points.map(\.segment)) == [0, 1])
        #expect(result.points.last?.segment == 1)
    }

    @Test("the histogram counts five seconds a sample, with a zero bin either side, in 20 W bins for a ride")
    func histogram() throws {
        let samples = power([200, 205, 215, 240])
        let run = try #require(makePower(activity: activity(power: samples), duration: 600))
        #expect(run.binWatts == 10)
        #expect(run.bins.first == ActivityPower.Bin(watts: 190, minutes: 0))
        #expect(run.bins.last == ActivityPower.Bin(watts: 250, minutes: 0))
        #expect(run.bins.first { $0.watts == 200 }?.minutes == 10.0 / 60)
        #expect(abs(run.bins.reduce(0) { $0 + $1.minutes } - 20.0 / 60) < 1e-9)

        let ride = try #require(makePower(activity: activity(.cycling, power: samples), duration: 600))
        #expect(ride.binWatts == 20)
        #expect(ride.bins.first { $0.watts == 200 }?.minutes == 15.0 / 60)
    }

    @Test("coasting at zero starts the histogram at zero, without a bin below it")
    func coasting() throws {
        let result = try #require(makePower(activity: activity(.cycling, power: power([0, 0, 180, 200])), duration: 600))
        #expect(result.bins.first == ActivityPower.Bin(watts: 0, minutes: 10.0 / 60))
        #expect(result.histogramDomain.lowerBound == 0)
    }

    @Test("the top 1 % of the time is left out of the histogram, so a spike doesn't stretch it")
    func spike() throws {
        let samples = power(Array(repeating: 250, count: 99) + [900])
        let result = try #require(makePower(activity: activity(power: samples), duration: 600))
        #expect(result.bins.last == ActivityPower.Bin(watts: 260, minutes: 0))
        #expect(result.histogramDomain.upperBound == 270)
    }

    @Test("a quiet effort still gets an axis 100 W tall")
    func axisFloor() throws {
        let result = try #require(makePower(activity: activity(power: power([20, 30, 40])), duration: 600))
        #expect(result.yDomain == 0...100)
    }

    @Test("a reading alone between two pauses is a dot; the rest are lines")
    func lonePoints() throws {
        let samples = power([200, 210, 220]) + power([300], from: 600) + power([230, 240], from: 1_200)
        let result = try #require(makePower(activity: activity(power: samples, duration: 1_300), duration: 1_300))
        #expect(result.lonePoints.map(\.watts) == [300])
    }

    @Test("VoiceOver hears the figures, and the histogram's peak, range and marker")
    func spoken() throws {
        let short = try #require(makePower(activity: activity(power: power([200, 300])), duration: 600))
        #expect(short.spokenSummary == "average 250 W, maximum 250 W")
        let samples = power([200, 245, 245, 245, 330])
        let result = try #require(makePower(activity: activity(power: samples), duration: 600))
        #expect(result.spokenHistogram() == "most time at 240 to 250 W, from 200 to 340 W")
        #expect(result.spokenHistogram(marking: 251.4) == "most time at 240 to 250 W, from 200 to 340 W, marked at 251 W")
    }

    @Test("the view model has the power of an activity that recorded it")
    func viewModel() {
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let withPower = ActivityDetailViewModel(activity: activity(power: power([250, 260, 270])), athlete: athlete)
        #expect(withPower.power != nil)
        #expect(ActivityDetailViewModel(activity: activity(power: []), athlete: athlete).power == nil)
    }

    @Test("the histogram's zone spans cover its axis, and one span without zones")
    func histogramZoneSpans() throws {
        let zoned = try #require(makePower(
            activity: activity(power: power([150, 210, 260])), duration: 600, athlete: athlete(threshold: 250)))
        let spans = zoned.histogramZoneSpans
        #expect(spans.first?.lower == zoned.histogramDomain.lowerBound)
        #expect(spans.last?.upper == zoned.histogramDomain.upperBound)
        for (before, after) in zip(spans, spans.dropFirst()) { #expect(before.upper == after.lower) }
        #expect(spans.allSatisfy { $0.zone != nil })

        let plain = try #require(makePower(
            activity: activity(power: power([150, 210, 260])), duration: 600, athlete: athlete(threshold: nil)))
        #expect(plain.histogramZoneSpans.count == 1)
        #expect(plain.histogramZoneSpans[0].zone == nil)
    }

    @Test("the histogram's curve is read between the bins' centres")
    func histogramMinutesInterpolates() throws {
        let result = try #require(makePower(
            activity: activity(power: power([150, 210, 260])), duration: 600, athlete: athlete(threshold: nil)))
        let first = try #require(result.bins.first)
        let centre = first.watts + result.binWatts / 2
        #expect(result.histogramMinutes(at: centre) == first.minutes)
        #expect(result.histogramMinutes(at: -100) == first.minutes)
        let last = try #require(result.bins.last)
        #expect(result.histogramMinutes(at: 10_000) == last.minutes)
    }

    @Test("the zones are those of the activity's power source, and the Watch's while it isn't recorded (IOS-184)")
    func zonesOfThePowerSource() throws {
        let base = athlete(threshold: 250)
        let both = base.recordingPowerThreshold(PowerThresholdSettings(
            effectiveDate: start.addingTimeInterval(-86_400), sport: .running, powerSource: .stryd, thresholdWatts: 300))
        var run = activity(power: power([240, 250, 260]))

        // Not recorded: the Watch's threshold (250 W) applies.
        #expect(try #require(makePower(activity: run, duration: 600, athlete: both)).zoneRows[2].lowerWatts == 225)

        run.powerSource = .stryd
        #expect(try #require(makePower(activity: run, duration: 600, athlete: both)).zoneRows[2].lowerWatts == 270)

        // A ride that isn't read yet counts as a power meter's, not the Watch's.
        let ride = athlete(threshold: 200, sport: .cycling).recordingPowerThreshold(PowerThresholdSettings(
            effectiveDate: start.addingTimeInterval(-86_400), sport: .cycling, powerSource: .powerMeter, thresholdWatts: 220))
        #expect(try #require(makePower(
            activity: activity(.cycling, power: power([150, 200, 250])), duration: 600, athlete: ride)).zoneRows[3].lowerWatts == 198)

        // A source without a threshold has no zones, not another source's.
        run.powerSource = .powerMeter
        #expect(try #require(makePower(activity: run, duration: 600, athlete: both)).zoneRows.isEmpty)
    }

    /// An hour and ten minutes of 200 W with a heart rate of `first` until the middle of what counts, `second` after it.
    private func longRun(first: Double, second: Double) -> Activity {
        var run = activity(power: power(Array(repeating: 200, count: 840)), duration: 4_200)
        let middle = (600.0 + 4_200) / 2
        run.heartRate = (0..<4_200).map {
            HeartRateSample(time: start.addingTimeInterval(Double($0)), bpm: Double($0) < middle ? first : second)
        }
        return run
    }

    @Test("a long run with a drifting heart rate has a decoupling, with a sentence for what it means (IOS-188)")
    func decoupling() throws {
        let drifting = try #require(makePower(activity: longRun(first: 140, second: 150), duration: 4_200))
        // The text follows the device's number format, so the value is checked as a number.
        #expect(abs(try #require(drifting.decoupling).percent - 6.67) < 0.1)
        #expect(drifting.decouplingText?.hasSuffix(" %") == true)
        #expect(drifting.decouplingMeaning?.hasPrefix("Your heart rate rose") == true)
        let steady = try #require(makePower(activity: longRun(first: 140, second: 142), duration: 4_200))
        #expect(abs(try #require(steady.decoupling).percent - 1.41) < 0.1)
        #expect(steady.decouplingMeaning?.contains("Under 5 %") == true)
    }

    @Test("a short run, or one without heart rate, has no decoupling (IOS-188)")
    func noDecoupling() throws {
        let short = try #require(makePower(activity: activity(power: power(Array(repeating: 200, count: 120))), duration: 600))
        #expect(short.decoupling == nil && short.decouplingText == nil && short.decouplingMeaning == nil)
        var noHeartRate = longRun(first: 140, second: 150)
        noHeartRate.heartRate = []
        #expect(try #require(makePower(activity: noHeartRate, duration: 4_200)).decoupling == nil)
    }

    @Test("watts per kilogram use the mass on the day of the run, not today's (IOS-188)")
    func wattsPerKilogram() throws {
        var athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        athlete.bodyMassHistory = [
            BodyMassReading(date: start.addingTimeInterval(-86_400), kilograms: 80),
            BodyMassReading(date: start.addingTimeInterval(30 * 86_400), kilograms: 70),
        ]
        let run = activity(power: power(Array(repeating: 240, count: 120)))

        let result = try #require(makePower(activity: run, duration: 600, athlete: athlete))

        #expect(result.bodyMassKilograms == 80)
        #expect(abs(try #require(result.averageWattsPerKilogram) - 3.0) < 0.001)
        #expect(result.perKilogramCaption?.hasSuffix("average · 80 kg") == true)
        // Normalized power per kilogram follows the same mass.
        let normalizedWatts = try #require(result.stats.normalizedWatts)
        #expect(abs(try #require(result.normalizedWattsPerKilogram) - normalizedWatts / 80) < 0.001)
        #expect(result.spokenPerKilogramCaption?.contains("watts per kilogram on average") == true)
        #expect(result.spokenPerKilogramCaption?.hasSuffix("at 80 kilograms") == true)
        #expect(try #require(makePower(activity: run, duration: 600)).averageWattsPerKilogram == nil)
        #expect(try #require(makePower(activity: run, duration: 600)).perKilogramCaption == nil)
        #expect(try #require(makePower(activity: run, duration: 600)).spokenPerKilogramCaption == nil)

        // A run from before the first reading gets the first one.
        athlete.bodyMassHistory = [BodyMassReading(date: start.addingTimeInterval(86_400), kilograms: 75)]
        #expect(try #require(makePower(activity: run, duration: 600, athlete: athlete)).bodyMassKilograms == 75)
    }
}
