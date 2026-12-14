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

    @Test("no card without two readings")
    func nothing() {
        #expect(ActivityPower.make(activity: activity(power: nil), duration: 600) == nil)
        #expect(ActivityPower.make(activity: activity(power: power([250])), duration: 600) == nil)
    }

    @Test("the figures are TrainingKit's, and the axis starts at zero and reaches past the highest point")
    func figuresAndAxis() throws {
        let samples = power(Array(repeating: 240, count: 12) + Array(repeating: 330, count: 12))
        let result = try #require(ActivityPower.make(activity: activity(power: samples), duration: 600))
        #expect(result.stats == PowerStats(samples: samples))
        #expect(result.duration == 600)
        #expect(result.yDomain == 0...350)
        #expect(result.nearestPoint(to: 100)?.watts == 330)
    }

    @Test("a pause breaks the line into segments")
    func pause() throws {
        let samples = power([200, 210, 220]) + power([230, 240], from: 900)
        let result = try #require(ActivityPower.make(activity: activity(power: samples, duration: 1_000), duration: 1_000))
        #expect(Set(result.points.map(\.segment)) == [0, 1])
        #expect(result.points.last?.segment == 1)
    }

    @Test("the histogram counts five seconds a sample, with a zero bin either side, in 20 W bins for a ride")
    func histogram() throws {
        let samples = power([200, 205, 215, 240])
        let run = try #require(ActivityPower.make(activity: activity(power: samples), duration: 600))
        #expect(run.binWatts == 10)
        #expect(run.bins.first == ActivityPower.Bin(watts: 190, minutes: 0))
        #expect(run.bins.last == ActivityPower.Bin(watts: 250, minutes: 0))
        #expect(run.bins.first { $0.watts == 200 }?.minutes == 10.0 / 60)
        #expect(abs(run.bins.reduce(0) { $0 + $1.minutes } - 20.0 / 60) < 1e-9)

        let ride = try #require(ActivityPower.make(activity: activity(.cycling, power: samples), duration: 600))
        #expect(ride.binWatts == 20)
        #expect(ride.bins.first { $0.watts == 200 }?.minutes == 15.0 / 60)
    }

    @Test("coasting at zero starts the histogram at zero, without a bin below it")
    func coasting() throws {
        let result = try #require(ActivityPower.make(activity: activity(.cycling, power: power([0, 0, 180, 200])), duration: 600))
        #expect(result.bins.first == ActivityPower.Bin(watts: 0, minutes: 10.0 / 60))
        #expect(result.histogramDomain.lowerBound == 0)
    }

    @Test("the top 1 % of the time is left out of the histogram, so a spike doesn't stretch it")
    func spike() throws {
        let samples = power(Array(repeating: 250, count: 99) + [900])
        let result = try #require(ActivityPower.make(activity: activity(power: samples), duration: 600))
        #expect(result.bins.last == ActivityPower.Bin(watts: 260, minutes: 0))
        #expect(result.histogramDomain.upperBound == 270)
    }

    @Test("a quiet effort still gets an axis 100 W tall")
    func axisFloor() throws {
        let result = try #require(ActivityPower.make(activity: activity(power: power([20, 30, 40])), duration: 600))
        #expect(result.yDomain == 0...100)
    }

    @Test("a reading alone between two pauses is a dot; the rest are lines")
    func lonePoints() throws {
        let samples = power([200, 210, 220]) + power([300], from: 600) + power([230, 240], from: 1_200)
        let result = try #require(ActivityPower.make(activity: activity(power: samples, duration: 1_300), duration: 1_300))
        #expect(result.lonePoints.map(\.watts) == [300])
    }

    @Test("VoiceOver hears the figures, and the histogram's peak, range and marker")
    func spoken() throws {
        let short = try #require(ActivityPower.make(activity: activity(power: power([200, 300])), duration: 600))
        #expect(short.spokenSummary == "average 250 W, maximum 250 W")
        let samples = power([200, 245, 245, 245, 330])
        let result = try #require(ActivityPower.make(activity: activity(power: samples), duration: 600))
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
}
