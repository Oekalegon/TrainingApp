import CoreGraphics
import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("Intensity profile (IOS-106)")
struct IntensityProfileTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)
    private let locale = Locale(identifier: "en_GB")

    /// Karvonen zones from 50 to 190 bpm: zone 3 from 148 bpm, zone 4 from 162.
    private let athlete = AthleteProfile.fixture(restingHeartRateBPM: 50, maxHeartRateBPM: 190)

    private func run(_ blocks: [WorkoutBlock], sport: Sport = .running) -> StructuredWorkout {
        StructuredWorkout(name: "Run", sport: sport, blocks: blocks)
    }

    private func step(_ kind: StepKind, _ seconds: TimeInterval, _ target: IntensityTarget? = nil) -> WorkoutStep {
        WorkoutStep(kind: kind, goal: .time(seconds), target: target)
    }

    /// One sample every 10 s, at the bpm of the stretch it falls in.
    private func activity(
        _ stretches: [(seconds: Int, bpm: Double?)], sport: Sport = .running, duration: TimeInterval? = nil
    ) -> Activity {
        var samples: [HeartRateSample] = []
        var offset = 0
        for stretch in stretches {
            if let bpm = stretch.bpm {
                samples += stride(from: offset, to: offset + stretch.seconds, by: 10)
                    .map { HeartRateSample(time: start.addingTimeInterval(Double($0)), bpm: bpm) }
            }
            offset += stretch.seconds
        }
        return Activity(
            source: .manual, sport: sport, start: start, duration: duration ?? Double(offset), heartRate: samples
        )
    }

    private func zones(_ profile: IntensityProfile?) -> [HeartRateZone] {
        profile?.bars.map(\.zone) ?? []
    }

    @Test("a planned run's bars follow its steps and repetitions, as wide as they take")
    func planned() throws {
        let workout = run([
            WorkoutBlock(steps: [step(.warmup, 600, .heartRateZone(1))]),
            WorkoutBlock(
                steps: [step(.work, 300, .heartRateZone(4)), step(.recovery, 150, .heartRateZone(1))], repetitions: 2
            ),
            WorkoutBlock(steps: [step(.cooldown, 300, .heartRateZone(3))]),
        ])
        let profile = try #require(IntensityProfile.planned(workout, athlete: athlete))
        #expect(zones(profile) == [.recovery, .threshold, .recovery, .threshold, .recovery, .tempo])
        #expect(profile.bars.map { (bar: IntensityProfile.Bar) in (bar.width * 1800).rounded() } == [600, 300, 150, 300, 150, 300])
        #expect(profile.bars.first?.start == 0)
        #expect(abs(profile.bars.last!.start + profile.bars.last!.width - 1) < 1e-9)
    }

    @Test("steps without a target take their role's zone; neighbours in a zone are one bar")
    func plannedDefaults() throws {
        let workout = run([WorkoutBlock(steps: [step(.warmup, 300), step(.recovery, 300), step(.work, 600)])])
        let profile = try #require(IntensityProfile.planned(workout, athlete: athlete))
        #expect(zones(profile) == [.recovery, .tempo])
        #expect(profile.bars.map(\.width) == [0.5, 0.5])
    }

    @Test("a hard warm-up shows as hard")
    func hardWarmup() {
        let workout = run([WorkoutBlock(steps: [step(.warmup, 300, .heartRateZone(5))])])
        #expect(zones(IntensityProfile.planned(workout, athlete: athlete)) == [.anaerobic])
    }

    @Test("only runs with time have a planned profile")
    func noPlanned() {
        let ride = run([WorkoutBlock(steps: [step(.work, 600)])], sport: .cycling)
        #expect(IntensityProfile.planned(ride, athlete: athlete) == nil)
        #expect(IntensityProfile.planned(run([]), athlete: athlete) == nil)
        let never = run([WorkoutBlock(steps: [step(.work, 600)], repetitions: 0)])
        #expect(IntensityProfile.planned(never, athlete: athlete) == nil)
    }

    @Test("a done run's bars follow its heart rate over time, zone by zone")
    func performed() throws {
        let profile = try #require(IntensityProfile.performed(
            activity([(1200, 130), (1200, 155), (1200, 175)]), athlete: athlete
        ))
        #expect(zones(profile) == [.recovery, .tempo, .threshold])
        for (bar, expected) in zip(profile.bars, [0.0, 1.0 / 3, 2.0 / 3]) {
            #expect(abs(bar.start - expected) < 0.02)
        }
        #expect(abs(profile.share(of: .tempo) - 1.0 / 3) < 0.02)
    }

    @Test("a done run below zone 1 counts as zone 1, and at the top as zone 5")
    func performedEdges() throws {
        let profile = try #require(IntensityProfile.performed(activity([(1200, 70), (1200, 185)]), athlete: athlete))
        #expect(zones(profile) == [.recovery, .anaerobic])
    }

    @Test("a pause leaves a gap")
    func pause() throws {
        let profile = try #require(IntensityProfile.performed(
            activity([(1200, 130), (1200, nil), (1200, 130)]), athlete: athlete
        ))
        #expect(profile.bars.count == 2)
        #expect(abs(profile.bars[0].width - 1.0 / 3) < 0.02)
        #expect(abs(profile.bars[1].start - 2.0 / 3) < 0.02)
    }

    @Test("samples past the duration stay within the card")
    func longerSamples() throws {
        let profile = try #require(IntensityProfile.performed(activity([(1200, 130)], duration: 600), athlete: athlete))
        let last = try #require(profile.bars.last)
        #expect(last.start + last.width <= 1 + 1e-9)
    }

    @Test("no profile for another sport, without heart rate or without zones")
    func noPerformed() {
        #expect(IntensityProfile.performed(activity([(600, 130)], sport: .strength), athlete: athlete) == nil)
        #expect(IntensityProfile.performed(activity([(600, nil)]), athlete: athlete) == nil)
        #expect(IntensityProfile.performed(activity([(600, 130)]), athlete: .fixture()) == nil)
    }

    @Test("the spread is said in words, without empty zones")
    func spoken() {
        let profile = IntensityProfile(bars: [
            .init(start: 0, width: 0.7, zone: .recovery), .init(start: 0.7, width: 0.299, zone: .threshold),
            .init(start: 0.999, width: 0.001, zone: .tempo),
        ])
        #expect(profile.spokenSpread(locale: locale) == "Intensity profile: 70% zone 1, 30% zone 4")
    }

    @Test("a stray sample long after the run doesn't squeeze the bars")
    func straySample() throws {
        var run = activity([(600, 130)])
        run.heartRate.append(HeartRateSample(time: start.addingTimeInterval(7200), bpm: 90))
        let bar = try #require(IntensityProfile.performed(run, athlete: athlete)?.bars.last)
        #expect(bar.start + bar.width > 0.98)
    }

    @Test("pace, effort and heart-rate targets set a warm-up's zone too")
    func targets() {
        func level(_ target: IntensityTarget, athlete: AthleteProfile) -> [HeartRateZone] {
            zones(IntensityProfile.planned(run([WorkoutBlock(steps: [step(.warmup, 300, target)])]), athlete: athlete))
        }
        let fast = athlete.paceModel.secondsPerMeter(atZone: 5) * 1000
        #expect(level(.pace(fast...fast), athlete: athlete) == [.anaerobic])
        #expect(level(.rpe(9), athlete: athlete) == [.anaerobic])
        // An RPE has the zone of its effort, not only hard or easy (IOS-173).
        #expect(level(.rpe(3), athlete: athlete) == [.aerobic])
        #expect(level(.rpe(6), athlete: athlete) == [.threshold])
        #expect(level(.heartRateRange(150, 158), athlete: athlete) == [.tempo])
        #expect(level(.heartRateRange(165, 170), athlete: athlete) == [.threshold])
    }

    @Test("a heart-rate range that can't be read leaves the step its role's zone")
    func unreadableRange() {
        var athlete = athlete
        athlete.heartRateZoneHistory = [HeartRateZoneSettings(
            effectiveDate: .distantPast, restingHeartRateBPM: 50, maxHeartRateBPM: 190, zoneMethod: .lactateThreshold
        )]
        let workout = run([WorkoutBlock(steps: [step(.warmup, 300, .heartRateRange(175, 180))])])
        #expect(zones(IntensityProfile.planned(workout, athlete: athlete)) == [.recovery])
    }

    @Test("the strip is level unless colour mustn't be the only sign")
    func strip() {
        func heights(_ differentiate: Bool) -> [CGFloat] {
            HeartRateZone.allCases.map {
                IntensityProfileView.stripHeight(of: $0, differentiateWithoutColor: differentiate)
            }
        }
        #expect(Set(heights(false)).count == 1)
        #expect(heights(true) == heights(true).sorted())
        #expect(Set(heights(true)).count == 5)
    }
}
