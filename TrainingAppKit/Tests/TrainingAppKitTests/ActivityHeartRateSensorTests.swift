import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("Heart rate sensor line")
struct ActivityHeartRateSensorTests {
    private let strap = HeartRateSensor(name: "COROS HEART RATE 75C313", model: "COROS HR31", sourceName: "Bluetooth Device")
    private let watch = HeartRateSensor(name: "Apple Watch", model: "Watch", sourceName: "A Watch")

    @Test("every sensor is named in the order given")
    func several() {
        #expect(ActivityHeartRate.sensorNames([strap, watch]) == ["COROS HR31", "Apple Watch"])
        #expect(ActivityHeartRate.sensorNames([watch, strap]) == ["Apple Watch", "COROS HR31"])
    }

    @Test("the source stands in for a sensor without a device, and a name is listed once")
    func fallbacks() {
        let source = HeartRateSensor(sourceName: "Some App")
        #expect(ActivityHeartRate.sensorNames([source]) == ["Some App"])
        #expect(ActivityHeartRate.sensorNames([watch, watch]) == ["Apple Watch"])
    }

    @Test("no line without a named sensor")
    func none() {
        #expect(ActivityHeartRate.sensorNames(nil) == [])
        #expect(ActivityHeartRate.sensorNames([]) == [])
        #expect(ActivityHeartRate.sensorNames([HeartRateSensor(manufacturer: "COROS")]) == [])
    }

    private func heartRate(sensors: [HeartRateSensor]?) -> ActivityHeartRate? {
        let start = Date(timeIntervalSince1970: 1_797_872_400)
        let activity = Activity(
            source: .manual, sport: .running, start: start, duration: 600,
            heartRate: [
                HeartRateSample(time: start, bpm: 140), HeartRateSample(time: start.addingTimeInterval(5), bpm: 142)
            ],
            heartRateSensors: sensors
        )
        return ActivityDetailViewModel(
            activity: activity, athlete: .fixture(timeZoneIdentifier: "UTC", restingHeartRateBPM: 50, maxHeartRateBPM: 190)
        ).heartRate
    }

    @Test("the card gets the activity's sensors, written and spoken, in the plural for several")
    func card() {
        #expect(heartRate(sensors: [strap, watch])?.sensorText == "COROS HR31, Apple Watch")
        #expect(heartRate(sensors: [strap, watch])?.spokenSensorText == "Heart rate sensors, COROS HR31, Apple Watch")
        #expect(heartRate(sensors: [strap])?.spokenSensorText == "Heart rate sensor, COROS HR31")
        #expect(heartRate(sensors: nil)?.sensorText == nil)
        #expect(heartRate(sensors: nil)?.spokenSensorText == nil)
    }

    @Test("a failing backfill is swallowed")
    func backfillFailure() async {
        struct Failure: Error {}
        var ran = false
        await HeartRateSensorBackfill.run {
            ran = true
            throw Failure()
        }
        #expect(ran)
    }
}
