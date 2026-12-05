import Foundation
import Testing
@testable import TrainingAppKit

@MainActor
@Suite("Day header (IOS-101)")
struct DayHeaderTitleTests {
    @Test("the header names the day and gives its date, in the athlete's time zone")
    func texts() throws {
        // Tuesday 1 December 2026, 23:30 UTC: already Wednesday in Amsterdam.
        let date = Date(timeIntervalSince1970: 1_796_167_800)
        let locale = Locale(identifier: "en_GB")
        let utc = try #require(TimeZone(identifier: "UTC"))
        let amsterdam = try #require(TimeZone(identifier: "Europe/Amsterdam"))

        #expect(DayHeaderTitle.nameText(date, timeZone: utc, locale: locale) == "Tuesday")
        #expect(DayHeaderTitle.dateText(date, timeZone: utc, locale: locale) == "1 December")
        #expect(DayHeaderTitle.nameText(date, timeZone: amsterdam, locale: locale) == "Wednesday")
        #expect(DayHeaderTitle.dateText(date, timeZone: amsterdam, locale: locale) == "2 December")
    }
}
