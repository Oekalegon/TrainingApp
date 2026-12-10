import Foundation
import SwiftUI
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("ActivityBestEfforts")
struct ActivityBestEffortTests {
    private func measure(_ system: DistanceSystem = .metric) throws -> ActivityPaceMeasure {
        try #require(ActivityPaceMeasure(sport: .running, system: system))
    }

    private func effort(_ distance: BestEffortDistance, start: Double = 0, duration: Double) -> BestEffort {
        BestEffort(distanceMeters: distance.meters, startOffset: start, duration: duration)
    }

    @Test("rows are in order of distance, with the pace per unit and where the effort was")
    func rows() throws {
        let rows = ActivityBestEffortRow.make(
            efforts: [effort(.kilometer1, start: 600, duration: 300), effort(.meters400, start: 30, duration: 100)],
            measure: try measure())
        #expect(rows.map(\.id) == [.meters400, .kilometer1])
        #expect(rows.map(\.value) == [250, 300])
        #expect(rows[1].span == 600...900)
        #expect(rows[1].seconds == 300)
    }

    @Test("the fastest effort is the brightest, graded like the splits")
    func brightness() throws {
        let rows = ActivityBestEffortRow.make(
            efforts: [effort(.meters400, duration: 96), effort(.kilometer1, duration: 300), effort(.kilometers5, duration: 1700)],
            measure: try measure())
        #expect(rows.map { ActivityBar.opacity(strength: $0.strength) }.first == 1)
        #expect(rows.map(\.strength) == [1, 0.4, 0])
        #expect(ActivityBar.opacity(strength: 0) == ActivityBar.faintest)
        let alone = ActivityBestEffortRow.make(efforts: [effort(.kilometer1, duration: 300)], measure: try measure())
        #expect(alone.map(\.strength) == [1])
    }

    @Test("a distance listed twice gets one row, and no stretch reaches past the time axis")
    func duplicatesAndEnd() throws {
        let rows = ActivityBestEffortRow.make(
            efforts: [effort(.kilometer1, start: -2, duration: 300), effort(.kilometer1, start: 10, duration: 320)],
            measure: try measure(), end: 290)
        #expect(rows.count == 1)
        #expect(rows[0].span == 0...290)
        #expect(rows[0].seconds == 300)
    }

    @Test("the axis writes round paces, as plotted")
    func ticks() throws {
        #expect(ActivityBestEffortRow.plottedTicks(in: -365 ... -240, measure: try measure()) == [-240, -300, -360])
    }

    @Test("a run without stored efforts has them worked out on the screen, and only as a run")
    func workedOutWhenMissing() throws {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let activity = Activity(
            source: .manual, sport: .walking, start: start, duration: 600, distanceMeters: 2000,
            speed: stride(from: 0.0, through: 600, by: 5).map {
                SpeedSample(time: start.addingTimeInterval($0), metersPerSecond: 10.0 / 3)
            })
        let viewModel = ActivityDetailViewModel(activity: activity, athlete: AthleteProfile.fixture(timeZoneIdentifier: "UTC"))
        let rows = viewModel.bestEffortRows(sport: .running, measure: try measure())
        #expect(rows.map(\.id) == [.meters400, .meters800, .kilometer1, .mile1])
        #expect(rows[2].seconds.rounded() == 300)
        #expect(viewModel.bestEffortRows(sport: .walking, measure: try measure()).isEmpty)
    }

    @Test("each bar ends at its pace and starts at its own place, with a longer tail the faster")
    func spans() throws {
        let rows = ActivityBestEffortRow.make(
            efforts: [effort(.meters400, duration: 96), effort(.kilometer1, duration: 300), effort(.kilometers5, duration: 1700)],
            measure: try measure())
        let domain = ActivityBestEffortRow.plottedDomain(of: rows, measure: try measure())
        let spans = ActivityBestEffortRow.plottedSpans(of: rows, measure: try measure())
        let ordered = try [BestEffortDistance.kilometers5, .kilometer1, .meters400].map { try #require(spans[$0]) }
        #expect(ordered.map(\.upperBound) == [-340, -300, -240])
        #expect(domain.upperBound == -240)
        #expect(ordered.allSatisfy { $0.lowerBound >= domain.lowerBound })
        #expect(ordered[0].lowerBound < ordered[1].lowerBound && ordered[1].lowerBound < ordered[2].lowerBound)
        let tails = ordered.map { $0.upperBound - $0.lowerBound }
        #expect(tails[0] < tails[1] && tails[1] < tails[2])
    }

    @Test("efforts close together are not stretched apart")
    func narrowDomain() throws {
        let rows = ActivityBestEffortRow.make(
            efforts: [effort(.kilometer1, duration: 300), effort(.kilometers5, duration: 1505)], measure: try measure())
        #expect(ActivityBestEffortRow.plottedDomain(of: rows, measure: try measure()) == -330 ... -300)
        #expect(ActivityBestEffortRow.plottedDomain(of: [], measure: try measure()) == 0...1)
    }

    @Test("a miles athlete gets the pace per mile")
    func miles() throws {
        let rows = ActivityBestEffortRow.make(efforts: [effort(.mile1, duration: 480)], measure: try measure(.imperial))
        #expect(rows.map(\.value) == [480])
    }

    @Test("efforts not worked out, none, or of an unknown distance give no rows")
    func empty() throws {
        #expect(ActivityBestEffortRow.make(efforts: nil, measure: try measure()).isEmpty)
        #expect(ActivityBestEffortRow.make(efforts: [], measure: try measure()).isEmpty)
        let unknown = BestEffort(distanceMeters: 3000, startOffset: 0, duration: 900)
        #expect(ActivityBestEffortRow.make(efforts: [unknown], measure: try measure()).isEmpty)
    }

    @Test("VoiceOver hears the time, the pace and where in the activity")
    func spoken() throws {
        let row = try #require(ActivityBestEffortRow.make(
            efforts: [effort(.kilometer1, start: 754, duration: 245)], measure: try measure()).first)
        #expect(row.id.spokenTitle == "1 kilometer")
        #expect(row.spanText == "From 12:34 to 16:39")
        #expect(row.spokenValue(measure: try measure()).hasSuffix("4:05 /km, from 12:34 to 16:39 into the activity"))
    }

    @Test("every distance has a name")
    func titles() {
        #expect(BestEffortDistance.allCases.map(\.title)
            == ["400 m", "800 m", "1 km", "1 mile", "5 km", "10 km", "Half marathon", "Marathon"])
    }

    @Test("a bar's arrowhead reaches the end at mid height, and a very short bar stays inside its width")
    func arrow() {
        let long = ArrowBar().path(in: CGRect(x: 0, y: 0, width: 100, height: 20))
        #expect(long.boundingRect == CGRect(x: 0, y: 0, width: 100, height: 20))
        #expect(long.contains(CGPoint(x: 99, y: 10)))
        #expect(!long.contains(CGPoint(x: 99, y: 2)))
        let short = ArrowBar().path(in: CGRect(x: 0, y: 0, width: 4, height: 20))
        #expect(short.boundingRect.width == 4)
    }

    @Test("a failing backfill is swallowed")
    func backfillFailure() async {
        struct Failure: Error {}
        var ran = false
        await BestEffortsBackfill.run {
            ran = true
            throw Failure()
        }
        #expect(ran)
    }
}
