import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("Grade-adjusted pace on the pace and splits cards (IOS-133)")
struct ActivityGradeAdjustedTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)
    private let measure = ActivityPaceMeasure(sport: .running, system: .metric)!

    /// A 40 minute run at 3 m/s whose altitude rises by `grade` per metre in its second half, readings every 5 s.
    private func run(grade: Double, sport: Sport = .running) -> Activity {
        var height = 100.0
        var speeds: [SpeedSample] = []
        var elevation: [ElevationSample] = []
        for index in 0..<480 {
            let time = start.addingTimeInterval(Double(index) * 5)
            speeds.append(SpeedSample(time: time, metersPerSecond: 3))
            elevation.append(ElevationSample(time: time, meters: height))
            if index >= 240 { height += grade * 15 }
        }
        return Activity(
            source: .manual, sport: sport, start: start, duration: 2400, speed: speeds, elevationSamples: elevation)
    }

    private func viewModel(_ activity: Activity) -> ActivityDetailViewModel {
        ActivityDetailViewModel(activity: activity, athlete: AthleteProfile.fixture(timeZoneIdentifier: "UTC"))
    }

    /// A fit dated `days` from the run's start, with the uphill scale `uphill`.
    private func fit(days: Double, uphill: Double) -> GradeCostFitRecord {
        GradeCostFitRecord(
            date: start.addingTimeInterval(days * 86_400), uphillScale: uphill, downhillScale: 1, riseSeconds: 30,
            fallSeconds: 60, uphillSeconds: 3_000, downhillSeconds: 3_000, runCount: 12, isBetter: true)
    }

    private func viewModel(_ activity: Activity, fits: [GradeCostFitRecord]) -> ActivityDetailViewModel {
        var athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        athlete.gradeCostFits = fits
        return ActivityDetailViewModel(activity: activity, athlete: athlete)
    }

    @Test("the grade-adjusted pace follows the athlete's curve of the run's day, in the chart, the average and the splits (IOS-189)")
    func personalCurve() throws {
        let hilly = run(grade: 0.06)
        let standard = try #require(viewModel(hilly).gradeAdjusted).averageSecondsPerKilometer
        // A climb that costs more is worth more flat distance, so the grade-adjusted pace is faster.
        let costlier = viewModel(hilly, fits: [fit(days: -14, uphill: 1.2), fit(days: -7, uphill: 1.2)])
        let cheaper = viewModel(hilly, fits: [fit(days: -14, uphill: 0.8), fit(days: -7, uphill: 0.8)])
        #expect(try #require(costlier.gradeAdjusted).averageSecondsPerKilometer < standard)
        #expect(try #require(cheaper.gradeAdjusted).averageSecondsPerKilometer > standard)
        let climb = { (model: ActivityDetailViewModel) in
            model.splitRows(measure: measure).compactMap(\.gradeAdjustedValue).min() ?? 0
        }
        #expect(climb(costlier) != climb(viewModel(hilly)))

        // A curve that took effect after the run leaves it as it was.
        let later = viewModel(hilly, fits: [fit(days: 7, uphill: 1.2), fit(days: 14, uphill: 1.2)])
        #expect(try #require(later.gradeAdjusted).averageSecondsPerKilometer == standard)
    }

    @Test("a hilly run has a grade-adjusted pace, faster than its pace, on a line at the pace line's times")
    func hilly() throws {
        let model = viewModel(run(grade: 0.06))
        let adjusted = try #require(model.gradeAdjusted)
        let paceAverage = 1000 / 3.0
        #expect(adjusted.averageSecondsPerKilometer < paceAverage)
        // At most as many readings as a chart draws, each at a time the pace line has a reading at.
        #expect(adjusted.points.count <= ActivityChartData.maximumPoints)
        #expect(adjusted.points.count > ActivityChartData.maximumPoints / 2)
        let paceTimes = Set(model.chartData.pace.map(\.elapsed))
        #expect(adjusted.points.allSatisfy { paceTimes.contains($0.elapsed) })
        // Flat first half: the same as the pace; the climb: much faster.
        let early = try #require(adjusted.points.first { $0.elapsed > 600 && $0.elapsed < 700 })
        let late = try #require(adjusted.points.first { $0.elapsed > 1800 && $0.elapsed < 1900 })
        #expect(abs((early.unclamped ?? early.value) - paceAverage) < 5)
        #expect((late.unclamped ?? late.value) < paceAverage * 0.8)
        // One range for both charts, holding the fast end of each: nothing is cut off at the top.
        #expect(adjusted.domain == model.chartData.paceDomain)
        let fastest = min(
            model.chartData.pace.map { $0.unclamped ?? $0.value }.min() ?? .infinity,
            adjusted.points.map { $0.unclamped ?? $0.value }.min() ?? .infinity)
        #expect(adjusted.domain.lowerBound < fastest)
        #expect(model.chartData.pace.allSatisfy { adjusted.domain.contains($0.value) })
        #expect(adjusted.points.allSatisfy { adjusted.domain.contains($0.value) })
    }

    @Test("a climb's grade-adjusted pace faster than any pace widens the pace chart's range, and the slow end stays")
    func sharedRange() throws {
        let hilly = viewModel(run(grade: 0.06))
        let flat = ActivityChartData.make(for: run(grade: 0.06), workout: nil)
        let base = try #require(flat.paceDomain)
        let shared = try #require(hilly.chartData.paceDomain)
        // GAP on the climb is about 4:03 /km, faster than the 5:33 /km pace: the fast end moves, the slow end doesn't.
        #expect(shared.lowerBound < base.lowerBound)
        #expect(shared.upperBound == base.upperBound)
        // The readings are the same; only where they are drawn can differ.
        #expect(hilly.chartData.pace.map { $0.unclamped } == flat.pace.map { $0.unclamped })
        #expect(hilly.chartData.pace.map(\.elapsed) == flat.pace.map(\.elapsed))
    }

    @Test("a flat run, a ride and a run without altitude have none")
    func notHilly() {
        #expect(viewModel(run(grade: 0.002)).gradeAdjusted == nil)
        #expect(viewModel(run(grade: 0.06, sport: .cycling)).gradeAdjusted == nil)
        var indoors = run(grade: 0.06)
        indoors.elevationSamples = nil
        #expect(viewModel(indoors).gradeAdjusted == nil)
    }

    @Test("the splits have a grade-adjusted pace on a hilly run, faster than the pace on the climb, and none on a flat one")
    func splitRows() throws {
        let hilly = viewModel(run(grade: 0.06)).splitRows(measure: measure)
        #expect(hilly.count == 8)
        #expect(hilly.allSatisfy { $0.gradeAdjustedValue != nil })
        let first = try #require(hilly.first), last = try #require(hilly.dropLast().last)
        // 3 m/s is 5:33 /km; a flat split reads the same, a climbing one reads faster (a smaller number).
        #expect(abs(try #require(first.gradeAdjustedValue) - first.split.value) < 1)
        #expect(try #require(last.gradeAdjustedValue) < last.split.value * 0.8)
        #expect(viewModel(run(grade: 0.002)).splitRows(measure: measure).allSatisfy { $0.gradeAdjustedValue == nil })
    }

    @Test("the grade-adjusted bars are one per split with a figure, and none for a flat run")
    func bars() throws {
        let rows = viewModel(run(grade: 0.06)).splitRows(measure: measure)
        let bars = ActivityBar.make(gradeAdjustedSplits: rows, measure: measure)
        #expect(bars.count == rows.filter { $0.span != nil }.count)
        #expect(bars.map(\.id) == rows.compactMap { $0.span == nil ? nil : $0.id })
        #expect(bars.allSatisfy { (0...1).contains($0.strength) })
        let flat = viewModel(run(grade: 0.002)).splitRows(measure: measure)
        #expect(ActivityBar.make(gradeAdjustedSplits: flat, measure: measure).isEmpty)
    }

    @Test("the average reads as the pace card writes a pace")
    func averageText() throws {
        let adjusted = try #require(viewModel(run(grade: 0.06)).gradeAdjusted)
        #expect(adjusted.averageText(in: measure).hasSuffix("/km"))
        let range = adjusted.plottedDomain(in: measure)
        #expect(range.lowerBound < range.upperBound)
    }
}

@Suite("Grade-adjusted pace: edges and what the views read (IOS-133)")
struct ActivityGradeAdjustedEdgeTests {
    private let measure = ActivityPaceMeasure(sport: .running, system: .metric)!

    private func row(id: Int, value: Double, adjusted: Double?, span: ClosedRange<Double>? = 0...300) -> ActivitySplitRow {
        let split = ActivitySplit(id: id, meters: 1000, seconds: 300, value: value, isPartial: false)
        return ActivitySplitRow(split: split, span: span, averageBPM: 150, gradeAdjustedValue: adjusted)
    }

    @Test("one split, or splits alike, are graded at full strength")
    func strength() {
        let one = ActivityBar.make(gradeAdjustedSplits: [row(id: 1, value: 330, adjusted: 300)], measure: measure)
        #expect(one.map(\.strength) == [1])
        let alike = ActivityBar.make(
            gradeAdjustedSplits: [row(id: 1, value: 330, adjusted: 300), row(id: 2, value: 340, adjusted: 300)],
            measure: measure)
        #expect(alike.map(\.strength) == [1, 1])
    }

    @Test("a split with no grade-adjusted figure or no span has no bar; one with a figure but no span still counts in the grading")
    func missing() {
        let rows = [
            row(id: 1, value: 330, adjusted: 330), row(id: 2, value: 330, adjusted: nil),
            row(id: 3, value: 330, adjusted: 270, span: nil), row(id: 4, value: 330, adjusted: 300),
        ]
        let bars = ActivityBar.make(gradeAdjustedSplits: rows, measure: measure)
        #expect(bars.map(\.id) == [1, 4])
        // Split 3 (270) has no span, so no bar, but it is the fastest, as the pace bars grade it too: 300 is half way.
        #expect(bars[1].strength == 0.5)
        #expect(bars[0].strength == 0)
    }

    @Test("a short last split is placed by its figure and held to the range of the whole ones")
    func partialLast() {
        let partial = ActivitySplit(id: 3, meters: 200, seconds: 50, value: 250, isPartial: true)
        let rows = [
            row(id: 1, value: 330, adjusted: 330), row(id: 2, value: 330, adjusted: 300),
            ActivitySplitRow(split: partial, span: 600...650, averageBPM: nil, gradeAdjustedValue: 240),
        ]
        let bars = ActivityBar.make(gradeAdjustedSplits: rows, measure: measure)
        #expect(bars.count == 3)
        #expect(bars[2].strength == 1)
        #expect(bars[0].strength == 0)
    }

    @Test("a row reads its grade-adjusted pace aloud on a hilly run, and says nothing of it otherwise")
    func spoken() {
        let hilly = row(id: 1, value: 330, adjusted: 300).spokenText(measure: measure)
        #expect(hilly.contains("grade-adjusted \(measure.text(300))"))
        #expect(hilly.contains("average heart rate 150"))
        let flat = row(id: 1, value: 330, adjusted: nil).spokenText(measure: measure)
        #expect(!flat.contains("grade-adjusted"))
    }
}

@Suite("A run's pace axis stops at 10 min/km (IOS-133)")
struct RunningPaceAxisTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    /// Readings every 5 s: `running` m/s for 600 s, then `walking` m/s for `walkSeconds`, then running again for 600 s.
    private func activity(sport: Sport, running: Double = 3, walking: Double = 1.2, walkSeconds: Double = 600) -> Activity {
        var speeds: [SpeedSample] = []
        var time = 0.0
        for (speed, seconds) in [(running, 600.0), (walking, walkSeconds), (running, 600.0)] {
            for _ in 0..<Int(seconds / 5) {
                speeds.append(SpeedSample(time: start.addingTimeInterval(time), metersPerSecond: speed))
                time += 5
            }
        }
        return Activity(source: .manual, sport: sport, start: start, duration: time, speed: speeds)
    }

    @Test("a walk in a run is drawn at the slow edge, which is 10 min/km, and keeps its real pace")
    func walkIsClamped() throws {
        let data = ActivityChartData.make(for: activity(sport: .running), workout: nil)
        let domain = try #require(data.paceDomain)
        #expect(domain.upperBound == 600)
        let walk = try #require(data.pace.first { $0.elapsed > 800 && $0.elapsed < 900 })
        #expect(walk.value == 600)
        // 1.2 m/s is 13:53 /km.
        #expect(abs((walk.unclamped ?? 0) - 1000 / 1.2) < 1)
        // The running is not squashed: the fast end is the running pace, near 5:33 /km, not far above it.
        #expect(domain.lowerBound < 1000 / 3.0 && domain.lowerBound > 1000 / 3.0 - 60)
    }

    @Test("other sports keep the axis they had")
    func otherSports() throws {
        let hiking = try #require(ActivityChartData.make(for: activity(sport: .hiking), workout: nil).paceDomain)
        #expect(hiking.upperBound > 600)
    }

    @Test("a slow runner's axis reaches 1.3 times the usual pace, so the running isn't clamped")
    func slowRunner() throws {
        // Running at 1.5 m/s (11:07 /km), walking at 0.9 m/s (18:31 /km).
        let data = ActivityChartData.make(
            for: activity(sport: .running, running: 1.5, walking: 0.9), workout: nil)
        let domain = try #require(data.paceDomain)
        let usual = 1000 / 1.5
        #expect(domain.upperBound > usual)
        #expect(abs(domain.upperBound - usual * 1.3) < 1)
        let running = try #require(data.pace.first { $0.elapsed > 100 && $0.elapsed < 200 })
        #expect(running.unclamped.map { abs($0 - usual) < 1 } ?? (abs(running.value - usual) < 1))
    }
}

@Suite("The split bars are graded by the pace axis, for pace and grade-adjusted pace alike (IOS-133)")
struct SplitBarStrengthTests {
    private let measure = ActivityPaceMeasure(sport: .running, system: .metric)!
    /// 7:00 /km at the bottom to 4:30 /km at the top, as plotted (a pace is negated).
    private let axis: ClosedRange<Double> = -420 ... -270

    private func row(id: Int, value: Double, adjusted: Double?) -> ActivitySplitRow {
        let split = ActivitySplit(id: id, meters: 1000, seconds: value, value: value, isPartial: false)
        return ActivitySplitRow(
            split: split, span: Double(id - 1) * 300 ... Double(id) * 300, averageBPM: nil, gradeAdjustedValue: adjusted)
    }

    @Test("a figure is as strong on the axis as it is high on it, whichever chart it is on")
    func sameFigureSameStrength() {
        let rows = [row(id: 1, value: 360, adjusted: 300), row(id: 2, value: 300, adjusted: 360)]
        let pace = ActivityBar.make(splits: rows, measure: measure, axis: axis)
        let adjusted = ActivityBar.make(gradeAdjustedSplits: rows, measure: measure, axis: axis)
        // 5:00 is 0.8 of the way up the axis, 6:00 is 0.4.
        #expect(abs(pace[1].strength - 0.8) < 1e-9)
        #expect(abs(pace[0].strength - 0.4) < 1e-9)
        #expect(abs(adjusted[0].strength - 0.8) < 1e-9)
        #expect(abs(adjusted[1].strength - 0.4) < 1e-9)
    }

    @Test("grade-adjusted splits faster than the pace are stronger than the pace splits")
    func fasterIsStronger() {
        let rows = (1...4).map { row(id: $0, value: 360, adjusted: 300) }
        let pace = ActivityBar.make(splits: rows, measure: measure, axis: axis)
        let adjusted = ActivityBar.make(gradeAdjustedSplits: rows, measure: measure, axis: axis)
        #expect(zip(pace, adjusted).allSatisfy { $0.strength < $1.strength })
        // No spread among the splits no longer reads as bright or faint by chance: all alike.
        #expect(Set(pace.map(\.strength)).count == 1)
        #expect(Set(adjusted.map(\.strength)).count == 1)
    }

    @Test("beyond the axis a bar is held to full or no strength; a flat axis gives full strength")
    func held() {
        #expect(ActivityBar.strength(of: 200, on: axis, measure: measure) == 1)
        #expect(ActivityBar.strength(of: 900, on: axis, measure: measure) == 0)
        #expect(ActivityBar.strength(of: 300, on: -300 ... -300, measure: measure) == 1)
    }

    @Test("without an axis the bars are graded among the splits, as the plan's steps are")
    func relativeWithoutAxis() {
        let rows = [row(id: 1, value: 360, adjusted: nil), row(id: 2, value: 300, adjusted: nil)]
        #expect(ActivityBar.make(splits: rows, measure: measure).map(\.strength) == [0, 1])
    }
}
