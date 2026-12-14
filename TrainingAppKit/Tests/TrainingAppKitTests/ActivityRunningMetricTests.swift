import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("ActivityRunningMetric (IOS-132)")
struct ActivityRunningMetricTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    /// A reading every 10 s from `values`, with a pause of `pause` seconds after index `pauseAfter`.
    private func times(_ count: Int, pauseAfter: Int? = nil, pause: Double = 300) -> [Date] {
        var time = 0.0
        return (0..<count).map { index in
            defer { time += index == pauseAfter ? pause : 10 }
            return start.addingTimeInterval(time)
        }
    }

    private func cadence(_ values: [Double], pauseAfter: Int? = nil) -> [CadenceSample] {
        zip(times(values.count, pauseAfter: pauseAfter), values).map { CadenceSample(time: $0, perMinute: $1) }
    }

    private func dynamics(_ values: [Double], pauseAfter: Int? = nil) -> [RunningDynamicsSample] {
        zip(times(values.count, pauseAfter: pauseAfter), values).map { RunningDynamicsSample(time: $0, value: $1) }
    }

    private func activity(
        _ sport: Sport = .running, cadence: [CadenceSample]? = nil, dynamics: RunningDynamicsSeries? = nil,
        speed: [SpeedSample] = [], duration: TimeInterval = 600
    ) -> Activity {
        Activity(
            source: .manual, sport: sport, start: start, duration: duration, speed: speed, cadenceSamples: cadence,
            runningDynamics: dynamics)
    }

    /// `text` with a decimal point whatever the device's locale writes.
    private func dotted(_ text: String) -> String { text.replacingOccurrences(of: ",", with: ".") }

    private func metrics(_ activity: Activity) -> [ActivityRunningMetric] {
        ActivityRunningMetric.make(activity: activity, duration: activity.duration)
    }

    private func metric(_ kind: ActivityRunningMetric.Kind, _ activity: Activity) -> ActivityRunningMetric? {
        metrics(activity).first { $0.kind == kind }
    }

    @Test("the pointer's line finds the reading nearest to its moment (MAC-112)")
    func nearestPoint() throws {
        let samples = cadence(Array(repeating: 170, count: 10))
        let found = try #require(self.metric(.cadence, activity(cadence: samples)))
        try #require(!found.points.isEmpty)
        for elapsed in [-5.0, 0, 14, 16, 45, 1000] {
            let expected = found.points.min { abs($0.elapsed - elapsed) < abs($1.elapsed - elapsed) }
            #expect(found.nearestPoint(to: elapsed)?.elapsed == expected?.elapsed)
        }
    }

    @Test("left out without readings, with a single one, or for a swim's cadence")
    func missingData() {
        #expect(metrics(activity()).isEmpty)
        #expect(metrics(activity(cadence: [])).isEmpty)
        #expect(metrics(activity(cadence: cadence([170]))).isEmpty)
        #expect(metrics(activity(.swimming, cadence: cadence([80, 85, 90]))).isEmpty)
    }

    @Test("the headline is the median with the 10th and 90th percentile, in time order")
    func medianAndRange() throws {
        let cadence = try #require(metric(.cadence, activity(cadence: cadence((0..<10).map { 160 + Double($0) * 2 }))))
        #expect(cadence.median == 169)
        #expect(cadence.low == 161)
        #expect(cadence.high == 177)
        #expect(cadence.medianText(in: .metric) == "169 spm")
        #expect(cadence.rangeText(in: .metric) == "161–177 spm")
    }

    @Test("walking and stops are left out of the figures, though the line still shows them")
    func walkingIsLeftOut() throws {
        // Walking at 1.0 m/s with a cadence of 110 for a minute, then running at 3 m/s at 170.
        let values = Array(repeating: 110.0, count: 6) + Array(repeating: 170.0, count: 12)
        let speeds = (0..<36).map { SpeedSample(time: start.addingTimeInterval(Double($0) * 5), metersPerSecond: $0 < 12 ? 1.0 : 3.0) }
        let result = try #require(metric(.cadence, activity(cadence: cadence(values), speed: speeds)))
        #expect(result.median == 170)
        #expect(result.low == 170)
        #expect(result.points.contains { $0.value < 120 })
    }

    @Test("without speed the cadence says what was running")
    func cadenceGate() throws {
        let values = Array(repeating: 100.0, count: 5) + Array(repeating: 172.0, count: 10)
        let result = try #require(metric(.cadence, activity(cadence: cadence(values))))
        #expect(result.median == 172)
    }

    @Test("a walk or a hike is not judged by its pace")
    func walkIsAllWalking() throws {
        let values = Array(repeating: 110.0, count: 10)
        let speeds = (0..<20).map { SpeedSample(time: start.addingTimeInterval(Double($0) * 5), metersPerSecond: 1.2) }
        let result = try #require(metric(.cadence, activity(.walking, cadence: cadence(values), speed: speeds)))
        #expect(result.median == 110)
    }

    @Test("a reading counts for how long it lasted")
    func weights() {
        // 160 for a whole window, 200 for one second.
        #expect((ActivityRunningMetric.percentile(0.5, of: [(160, 10), (200, 1)]) ?? 0) < 165)
        #expect(ActivityRunningMetric.percentile(0.5, of: [(160, 5), (200, 5)]) == 180)
        #expect(ActivityRunningMetric.percentile(0.5, of: [(160, 1), (170, 1), (180, 1)]) == 170)
        #expect(ActivityRunningMetric.percentile(0.1, of: [(160, 1), (170, 1), (180, 1)]) == 160)
        #expect(ActivityRunningMetric.percentile(0.5, of: []) == nil)
    }

    @Test("every metric comes from its own series, in the card's order, and shows none that is empty")
    func order() throws {
        let series = RunningDynamicsSeries(
            verticalOscillation: dynamics([8, 8.4, 8.2]), groundContactTime: dynamics([240, 250, 245]),
            strideLength: dynamics([1.0, 1.05, 1.1]))
        let all = metrics(activity(cadence: cadence([170, 172, 171]), dynamics: series))
        #expect(all.map(\.kind) == [.cadence, .groundContactTime, .verticalOscillation, .stepLength, .verticalRatio])
        let onlyContact = metrics(activity(dynamics: RunningDynamicsSeries(groundContactTime: dynamics([240, 250, 245]))))
        #expect(onlyContact.map(\.kind) == [.groundContactTime])
    }

    @Test("the vertical ratio is the oscillation over the step length at the same moment, in percent")
    func verticalRatio() throws {
        let series = RunningDynamicsSeries(
            verticalOscillation: dynamics([8, 8, 8, 8]), strideLength: dynamics([1.0, 1.0, 1.0, 1.0]))
        let ratio = try #require(metric(.verticalRatio, activity(dynamics: series)))
        #expect(ratio.median == 8)
        #expect(dotted(ratio.medianText(in: .metric)) == "8.0 %")
        // Without a step length there is no ratio.
        let oscillationOnly = RunningDynamicsSeries(verticalOscillation: dynamics([8, 8, 8]))
        #expect(metric(.verticalRatio, activity(dynamics: oscillationOnly)) == nil)
    }

    @Test("values are written in the unit of the system, and the step is a step")
    func units() throws {
        let series = RunningDynamicsSeries(
            verticalOscillation: dynamics([8, 8, 8]), groundContactTime: dynamics([250, 250, 250]),
            strideLength: dynamics([1.2, 1.2, 1.2]))
        let all = metrics(activity(dynamics: series))
        let step = try #require(all.first { $0.kind == .stepLength })
        #expect(step.kind.title == "Step Length")
        #expect(dotted(step.medianText(in: .metric)) == "1.20 m")
        #expect(step.medianText(in: .imperial).hasSuffix(" ft"))
        let oscillation = try #require(all.first { $0.kind == .verticalOscillation })
        #expect(dotted(oscillation.medianText(in: .metric)) == "8.0 cm")
        #expect(oscillation.medianText(in: .imperial).hasSuffix(" in"))
        let contact = try #require(all.first { $0.kind == .groundContactTime })
        #expect(contact.medianText(in: .metric) == "250 ms")
    }

    @Test("a pause starts a new segment, and a reading alone in one is its own")
    func segments() throws {
        let paused = try #require(metric(.cadence, activity(cadence: cadence([170, 172, 168, 171], pauseAfter: 1))))
        #expect(Set(paused.points.map(\.segment)) == [0, 1])
        let offsets = [0.0, 10, 20, 30, 40, 400, 800, 810, 820, 830, 840]
        let lone = offsets.map { CadenceSample(time: start.addingTimeInterval($0), perMinute: 170) }
        let alone = try #require(metric(.cadence, activity(cadence: lone)))
        let counts = Dictionary(alone.points.map { ($0.segment, 1) }, uniquingKeysWith: +)
        #expect(counts.values.contains(1))
        #expect(counts.count == 3)
    }

    @Test("the axis has room, at least the kind's span, rounded outwards")
    func domain() throws {
        let steady = try #require(metric(.cadence, activity(cadence: cadence([170, 171, 170]))))
        #expect(steady.yDomain == 150...190)
        let step = try #require(metric(.stepLength, activity(dynamics: RunningDynamicsSeries(strideLength: dynamics([1.0, 1.0, 1.0])))))
        #expect(step.yDomain.upperBound - step.yDomain.lowerBound >= 0.3)
    }

    @Test("long activities are averaged down to at most the chart's points")
    func downsamples() throws {
        let values = (0..<720).map { 160 + Double($0 % 20) }
        let long = activity(cadence: cadence(values), duration: 7200)
        let result = try #require(metric(.cadence, long))
        #expect(result.points.count <= ActivityChartData.maximumPoints)
        #expect(result.points.count > 100)
    }

    @Test("readings before the start and zero readings are left out, and unsorted ones are put in order")
    func filtersAndSorts() throws {
        let early = CadenceSample(time: start.addingTimeInterval(-30), perMinute: 250)
        let zero = CadenceSample(time: start.addingTimeInterval(15), perMinute: 0)
        let shuffled = (cadence([160, 170, 180]) + [early, zero]).reversed()
        let result = try #require(metric(.cadence, activity(cadence: Array(shuffled))))
        #expect(result.median == 170)
        #expect(result.points.map(\.elapsed) == result.points.map(\.elapsed).sorted())
        #expect(result.points.allSatisfy { $0.value < 250 })
    }

    @Test("the median is rated against the usual ranges, boundaries included", arguments: [
        (ActivityRunningMetric.Kind.cadence, 185.0, ActivityRunningMetric.Rating.excellent),
        (.cadence, 184, .good), (.cadence, 174, .good), (.cadence, 173, .fair), (.cadence, 163, .fair),
        (.cadence, 162, .low),
        (.groundContactTime, 217, .excellent), (.groundContactTime, 218, .good), (.groundContactTime, 249, .fair),
        (.groundContactTime, 278, .high),
        (.verticalOscillation, 6.3, .excellent), (.verticalOscillation, 6.4, .good), (.verticalOscillation, 8.2, .fair),
        (.verticalOscillation, 9.8, .high),
        (.verticalRatio, 6.0, .excellent), (.verticalRatio, 6.1, .good), (.verticalRatio, 7.5, .fair),
        (.verticalRatio, 8.7, .high),
    ])
    func ratings(kind: ActivityRunningMetric.Kind, value: Double, expected: ActivityRunningMetric.Rating) throws {
        let constant = [value, value, value]
        let series = RunningDynamicsSeries(
            verticalOscillation: kind == .verticalOscillation || kind == .verticalRatio ? dynamics(constant) : [],
            groundContactTime: kind == .groundContactTime ? dynamics(constant) : [],
            strideLength: kind == .verticalRatio ? dynamics([1.0, 1.0, 1.0]) : [])
        let result = try #require(metric(kind, activity(cadence: kind == .cadence ? cadence(constant) : nil, dynamics: series)))
        #expect(result.rating == expected)
    }

    @Test("step length has no rating, and the spoken summary says the rating")
    func noStepRating() throws {
        let step = RunningDynamicsSeries(strideLength: dynamics([1.0, 1.0, 1.0]))
        #expect(try #require(metric(.stepLength, activity(dynamics: step))).rating == nil)
        let cadenceMetric = try #require(metric(.cadence, activity(cadence: cadence([190, 190, 190]))))
        #expect(cadenceMetric.spokenSummary(in: .metric).hasSuffix(", rated excellent"))
    }

    @Test("a steep slow climb at a running cadence still counts, a slow walk does not")
    func steepClimbCounts() throws {
        // 1.0 m/s at a cadence of 160 for a minute, then 3 m/s at 180 for two; a walk at 1.0 m/s and 110 is left out.
        let values = Array(repeating: 160.0, count: 6) + Array(repeating: 180.0, count: 12)
        let speeds = (0..<36).map { SpeedSample(time: start.addingTimeInterval(Double($0) * 5), metersPerSecond: $0 < 12 ? 1.0 : 3.0) }
        let climbing = try #require(metric(.cadence, activity(cadence: cadence(values), speed: speeds)))
        #expect(climbing.low < 175)
        let walking = Array(repeating: 110.0, count: 6) + Array(repeating: 180.0, count: 12)
        let walked = try #require(metric(.cadence, activity(cadence: cadence(walking), speed: speeds)))
        #expect(walked.low == 180)
    }

    /// Two minutes at 3.33 m/s (5:00 /km) with a contact time of 230 ms, then two at 2.86 m/s (5:50 /km) with 260 ms.
    private func twoPaces(slowSeconds: Int = 120) -> Activity {
        let fast = Array(repeating: 230.0, count: 12), slow = Array(repeating: 260.0, count: slowSeconds / 10)
        let speeds = (0..<(24 + slowSeconds / 5)).map {
            SpeedSample(time: start.addingTimeInterval(Double($0) * 5), metersPerSecond: $0 < 24 ? 1000.0 / 300 : 1000.0 / 350)
        }
        let series = RunningDynamicsSeries(groundContactTime: dynamics(fast + slow))
        return activity(cadence: cadence(Array(repeating: 170, count: 12 + slowSeconds / 10)), dynamics: series, speed: speeds)
    }

    @Test("the median is worked out within each band of pace, fastest first")
    func paceBands() throws {
        let result = try #require(metric(.groundContactTime, twoPaces()))
        let bands = result.paceBands(in: .metric)
        #expect(bands.map(\.median) == [230, 260])
        #expect(bands.map(\.fastest) == [300, 330])
        #expect(bands.allSatisfy { $0.slowest - $0.fastest == 30 })
        #expect(bands.allSatisfy { $0.seconds >= 60 })
        #expect(ActivityPaceBandsTable.paceRange(bands[0], in: .metric) == "5:00–5:30 /km")
    }

    @Test("a band with under a minute of readings, or a run at one pace, shows no bands")
    func paceBandsNeedEnoughReadings() throws {
        #expect(try #require(metric(.groundContactTime, twoPaces(slowSeconds: 40))).paceBands(in: .metric).isEmpty)
        let steady = RunningDynamicsSeries(groundContactTime: dynamics(Array(repeating: 240, count: 24)))
        let speeds = (0..<48).map { SpeedSample(time: start.addingTimeInterval(Double($0) * 5), metersPerSecond: 3) }
        #expect(try #require(metric(.groundContactTime, activity(dynamics: steady, speed: speeds))).paceBands(in: .metric).isEmpty)
    }

    @Test("cadence and the vertical ratio are not compared by pace, and miles use wider bands")
    func paceBandsWhichMetrics() throws {
        let activity = twoPaces()
        #expect(try #require(metric(.cadence, activity)).paceBands(in: .metric).isEmpty)
        #expect(ActivityRunningMetric.bandWidth(in: .imperial) == 45)
        let miles = try #require(metric(.groundContactTime, activity)).paceBands(in: .imperial)
        #expect(miles.allSatisfy { $0.slowest - $0.fastest == 45 })
    }

    /// Four minutes at 3 m/s with a contact time of 230 ms on the flat and 260 ms on a 4.5 % climb, two minutes each.
    private func flatThenClimb() -> (activity: Activity, elevation: ActivityElevation?) {
        let speeds = (0..<48).map { SpeedSample(time: start.addingTimeInterval(Double($0) * 5), metersPerSecond: 3) }
        let altitudes = (0..<24).map { index in
            ElevationSample(time: start.addingTimeInterval(Double(index) * 10), meters: index < 12 ? 100 : 100 + Double(index - 11) * 1.35)
        }
        let series = RunningDynamicsSeries(groundContactTime: dynamics(Array(repeating: 230, count: 12) + Array(repeating: 260, count: 12)))
        let run = Activity(
            source: .manual, sport: .running, start: start, duration: 240, speed: speeds, elevationSamples: altitudes,
            cadenceSamples: cadence(Array(repeating: 170, count: 24)), runningDynamics: series)
        let elevation = ActivityElevation.make(
            activity: run, duration: 240, track: ActivityDistanceTrack(speed: run.speed, start: start))
        return (run, elevation)
    }

    @Test("the median is worked out within each grade zone, steepest climb first")
    func gradeBands() throws {
        let (run, elevation) = flatThenClimb()
        let result = try #require(ActivityRunningMetric.make(activity: run, duration: 240, elevation: elevation)
            .first { $0.kind == .groundContactTime })
        let bands = result.gradeBands()
        #expect(bands.map(\.zone) == [.moderateClimb, .gentle])
        #expect(bands.map(\.median) == [260, 230])
        #expect(bands.allSatisfy { $0.seconds >= 60 })
    }

    @Test("without the route's grades, or on one zone, or for cadence, there is no grade comparison")
    func gradeBandsNeedGrades() throws {
        let (run, elevation) = flatThenClimb()
        #expect(try #require(metric(.groundContactTime, run)).gradeBands().isEmpty)
        let metrics = ActivityRunningMetric.make(activity: run, duration: 240, elevation: elevation)
        #expect(try #require(metrics.first { $0.kind == .cadence }).gradeBands().isEmpty)
        let flat = RunningDynamicsSeries(groundContactTime: dynamics(Array(repeating: 240, count: 24)))
        let speeds = (0..<48).map { SpeedSample(time: start.addingTimeInterval(Double($0) * 5), metersPerSecond: 3) }
        let altitudes = (0..<24).map { ElevationSample(time: start.addingTimeInterval(Double($0) * 10), meters: 100) }
        let level = Activity(source: .manual, sport: .running, start: start, duration: 240, speed: speeds,
                             elevationSamples: altitudes, runningDynamics: flat)
        let levelElevation = ActivityElevation.make(
            activity: level, duration: 240, track: ActivityDistanceTrack(speed: level.speed, start: start))
        let single = ActivityRunningMetric.make(activity: level, duration: 240, elevation: levelElevation)
        #expect(try #require(single.first { $0.kind == .groundContactTime }).gradeBands().isEmpty)
    }

    @Test("each value is rated like the median, so a slow band can rate worse than the run")
    func ratingOfBands() throws {
        let result = try #require(metric(.groundContactTime, twoPaces()))
        #expect(result.rating(of: 230) == .good)
        #expect(result.rating(of: 260) == .fair)
        #expect(try #require(metric(.stepLength, activity(dynamics: RunningDynamicsSeries(strideLength: dynamics([1, 1.1, 1.2]))))).rating(of: 1.1) == nil)
    }

    /// Two minutes at 3 m/s, a cadence of `cadence` and a step of `step` metres.
    private func speedCheck(cadence value: Double, step: Double, seconds: Int = 120) -> ActivityRunningMetric.SpeedCheck? {
        let count = seconds / 10
        let speeds = (0..<(count * 2)).map { SpeedSample(time: start.addingTimeInterval(Double($0) * 5), metersPerSecond: 3) }
        let series = RunningDynamicsSeries(strideLength: dynamics(Array(repeating: step, count: count)))
        let run = activity(cadence: cadence(Array(repeating: value, count: count)), dynamics: series, speed: speeds)
        return metric(.cadence, run)?.speedCheck
    }

    @Test("the speed is the cadence times the step length, and a cadence of strides or a stride of a step is noticed")
    func speedChecks() {
        #expect(speedCheck(cadence: 180, step: 1.0) == .fits)
        #expect(speedCheck(cadence: 90, step: 1.0) == .cadenceInStrides)
        #expect(speedCheck(cadence: 180, step: 2.0) == .stepLengthInStrides)
        #expect(speedCheck(cadence: 180, step: 1.4) == .differs)
        #expect(speedCheck(cadence: 180, step: 1.0)?.note == nil)
        #expect(speedCheck(cadence: 90, step: 1.0)?.note?.contains("strides") == true)
    }

    @Test("the check needs a minute of cadence, step length and speed together")
    func speedCheckNeedsReadings() {
        #expect(speedCheck(cadence: 180, step: 1.0, seconds: 40) == nil)
        #expect(metric(.cadence, activity(cadence: cadence(Array(repeating: 180, count: 12))))?.speedCheck == nil)
    }

    @Test("a ride has a cadence card of revolutions a minute without rating, judged by its speed")
    func pedalCadence() throws {
        let speeds = (0..<24).map { SpeedSample(time: start.addingTimeInterval(Double($0) * 5), metersPerSecond: 8) }
        let ride = activity(.cycling, cadence: cadence([80, 85, 90, 0, 85, 88, 90, 86, 84, 85, 85, 85]), speed: speeds)
        let result = try #require(metrics(ride).first)
        #expect(result.kind == .pedalCadence)
        #expect(result.kind.title == "Cadence")
        #expect(result.text(result.median, in: .metric).hasSuffix("rpm"))
        #expect(result.rating == nil)
        #expect(result.speedCheck == nil)
        #expect(result.spokenSummary(in: .metric).contains("revolutions a minute"))
        #expect(metrics(ride).count == 1)
    }

    @Test("the step length is shown as a share of the athlete's height, and only with a height (IOS-154)")
    func shareOfHeight() throws {
        let run = activity(dynamics: RunningDynamicsSeries(strideLength: dynamics([1.1, 1.1, 1.1])))
        let withHeight = ActivityRunningMetric.make(activity: run, duration: 600, heightCentimeters: 180)
        let step = try #require(withHeight.first { $0.kind == .stepLength })
        #expect(abs(try #require(step.shareOfHeight) - 61.1) < 0.1)
        #expect(try #require(metric(.stepLength, run)).shareOfHeight == nil)
        let others = ActivityRunningMetric.make(
            activity: activity(cadence: cadence([170, 170, 170]), dynamics: RunningDynamicsSeries(strideLength: dynamics([1, 1, 1]))),
            duration: 600, heightCentimeters: 180)
        #expect(others.filter { $0.kind != .stepLength }.allSatisfy { $0.shareOfHeight == nil })
    }

    @Test("the detail view model passes the athlete's height to the step length (IOS-154)")
    func heightWiring() throws {
        func model(height: Double?) -> ActivityDetailViewModel {
            var athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
            athlete.heightCentimeters = height
            let run = Activity(
                source: .manual, sport: .running, start: start, duration: 600,
                runningDynamics: RunningDynamicsSeries(strideLength: dynamics([1.1, 1.1, 1.1])))
            return ActivityDetailViewModel(activity: run, athlete: athlete)
        }
        let step = try #require(model(height: 180).runningMetrics.first { $0.kind == .stepLength })
        #expect(abs(try #require(step.shareOfHeight) - 61.1) < 0.1)
        #expect(step.spokenSummary(in: .metric).hasSuffix("percent of your height"))
        #expect(try #require(model(height: nil).runningMetrics.first { $0.kind == .stepLength }).shareOfHeight == nil)
    }

    @Test("spoken summary names the unit")
    func spoken() throws {
        let result = try #require(metric(.cadence, activity(cadence: cadence([150, 182, 170]))))
        #expect(result.spokenSummary(in: .metric).hasPrefix("Median 170 steps a minute, from 150 to"))
    }

    @Test("the detail view model has the metrics for a run, and only the cadence for a ride, and none for a swim or without readings")
    func viewModelWiring() {
        func model(_ sport: Sport, _ cadence: [CadenceSample]?) -> ActivityDetailViewModel {
            ActivityDetailViewModel(
                activity: Activity(source: .manual, sport: sport, start: start, duration: 600, cadenceSamples: cadence),
                athlete: AthleteProfile.fixture(timeZoneIdentifier: "UTC"))
        }
        #expect(!model(.running, cadence([160, 170, 180])).runningMetrics.isEmpty)
        #expect(!model(.hiking, cadence([100, 110, 120])).runningMetrics.isEmpty)
        #expect(model(.cycling, cadence([80, 85, 90])).runningMetrics.map(\.kind) == [.pedalCadence])
        #expect(model(.swimming, cadence([80, 85, 90])).runningMetrics.isEmpty)
        #expect(model(.running, nil).runningMetrics.isEmpty)
    }
}
