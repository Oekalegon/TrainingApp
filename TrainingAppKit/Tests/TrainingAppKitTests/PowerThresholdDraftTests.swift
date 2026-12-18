import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("PowerThresholdDraft (IOS-180)")
struct PowerThresholdDraftTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("a new draft starts from the threshold in effect, or a typical one")
    func prefill() {
        let none = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        #expect(PowerThresholdDraft(sport: .running, athlete: none, effectiveDate: now).watts == 250)
        #expect(PowerThresholdDraft(sport: .cycling, athlete: none, effectiveDate: now).watts == 200)

        let known = none.recordingPowerThreshold(PowerThresholdSettings(
            effectiveDate: now.addingTimeInterval(-86_400), sport: .running, powerSource: .stryd, thresholdWatts: 281))
        #expect(PowerThresholdDraft(sport: .running, powerSource: .stryd, athlete: known, effectiveDate: now).watts == 281)
        // Another source has none of its own.
        #expect(PowerThresholdDraft(sport: .running, powerSource: .appleWatch, athlete: known, effectiveDate: now).watts == 250)
    }

    @Test("the entry it makes is typed in, for the chosen sport and source")
    func settings() {
        var draft = PowerThresholdDraft(athlete: .fixture(timeZoneIdentifier: "UTC"), effectiveDate: now)
        draft.sport = .cycling
        draft.powerSource = .powerMeter
        draft.watts = 230

        #expect(draft.settings == PowerThresholdSettings(
            effectiveDate: now, sport: .cycling, powerSource: .powerMeter, thresholdWatts: 230, source: .manual))
    }

    @Test("a threshold outside 50 to 700 W is refused with a message")
    func validation() {
        var draft = PowerThresholdDraft(athlete: .fixture(timeZoneIdentifier: "UTC"), effectiveDate: now)
        #expect(draft.validationMessage == nil)
        draft.watts = 49
        #expect(draft.validationMessage != nil)
        draft.watts = 701
        #expect(draft.validationMessage != nil)
        draft.watts = 700
        #expect(draft.validationMessage == nil)
    }

    @Test("a ride starts on a power meter, and changing the sport moves the source along unless it was chosen (IOS-184)")
    func sourceFollowsSport() {
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        var draft = PowerThresholdDraft(sport: .cycling, athlete: athlete, effectiveDate: .now)
        #expect(draft.powerSource == .powerMeter)
        draft.select(sport: .running)
        #expect(draft.powerSource == .appleWatch)
        draft.powerSource = .stryd
        draft.select(sport: .cycling)
        #expect(draft.powerSource == .stryd)
        #expect(draft.sport == .cycling)
    }
}
