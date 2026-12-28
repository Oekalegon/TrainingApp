import Foundation
import TrainingCore

/// One problem ``PlanEvaluator`` finds in what is planned, over the days in a row it holds for
/// (MAC-109): the same rule broken from 8 to 15 December is one issue, not eight.
public struct PlanIssue: Identifiable, Equatable, Sendable {
    /// What makes two findings the same problem. Form too low and form too high are the same rule but
    /// not the same problem, so the side of the limit counts too. The severity counts too, except for form: it is a risk on
    /// training days and a warning on the rest days between them (KIT-41), and that is one tired stretch.
    struct Kind: Hashable, Sendable {
        let rule: PlanRule
        var severity: Severity
        let isAboveLimit: Bool
        let subject: String?

        init(_ finding: PlanFinding) {
            rule = finding.rule
            severity = finding.rule == .tsbBand ? .warning : finding.severity
            isAboveLimit = finding.value > finding.threshold
            subject = finding.subject
        }
    }

    public struct ID: Hashable, Sendable {
        let kind: Kind
        let firstDay: Date
    }

    let kind: Kind
    public let firstDay: Date
    public let lastDay: Date
    /// The value furthest past the limit in these days.
    let worstValue: Double
    let limit: Double
    /// The race, for the form on race day.
    let raceName: String?
    /// The days of an error that are only a warning on their own: the rest days inside a tired stretch (KIT-41).
    var warningDays: Set<Date> = []

    public var id: ID { ID(kind: kind, firstDay: firstDay) }
    public var rule: PlanRule { kind.rule }
    public var severity: Severity { kind.severity }

    /// How severe the issue is on `date`, one of the days it covers.
    func severity(on date: Date, calendar: Calendar) -> Severity {
        warningDays.contains(calendar.startOfDay(for: date)) ? .warning : severity
    }

    /// `findings` as issues, in date order: one for each run of days in a row with the same problem, as severe as the worst
    /// of them.
    /// Form on race day is never run together over days: each day is another race.
    static func group(_ findings: [PlanFinding], races: [Race], calendar: Calendar) -> [PlanIssue] {
        var issues: [PlanIssue] = []
        for (kind, found) in Dictionary(grouping: findings, by: Kind.init) {
            var run: [PlanFinding] = []
            func close() {
                guard let first = run.first, let last = run.last else { return }
                let values = run.map(\.value)
                let worst = (kind.isAboveLimit ? values.max() : values.min()) ?? first.value
                let race = kind.rule == .raceDayTSB
                    ? races.first { calendar.isDate($0.date, inSameDayAs: first.day) }?.name : nil
                var shown = kind
                var warningDays: Set<Date> = []
                if run.contains(where: { $0.severity == .risk }) {
                    shown.severity = .risk
                    warningDays = Set(run.filter { $0.severity != .risk }.map { calendar.startOfDay(for: $0.day) })
                }
                issues.append(PlanIssue(
                    kind: shown, firstDay: first.day, lastDay: last.day, worstValue: worst,
                    limit: first.threshold, raceName: race, warningDays: warningDays
                ))
                run = []
            }
            for finding in found.sorted(by: { $0.day < $1.day }) {
                if let previous = run.last {
                    let gap = calendar.dateComponents(
                        [.day], from: calendar.startOfDay(for: previous.day), to: calendar.startOfDay(for: finding.day)
                    ).day ?? 0
                    if gap > (kind.rule == .raceDayTSB ? 0 : 1) { close() }
                }
                run.append(finding)
            }
            close()
        }
        return issues.sorted {
            ($0.firstDay, $0.title, $0.lastDay) < ($1.firstDay, $1.title, $1.lastDay)
        }
    }

    /// What is wrong, in a few words.
    var title: String {
        switch rule {
        case .tsbBand: kind.isAboveLimit ? "Form high: fitness is being lost" : "Form too low"
        case .monotony: "Training too monotonous"
        case .strain: "Strain unusually high"
        case .raceDayTSB:
            "Form \(kind.isAboveLimit ? "high" : "low") on \(raceName.map { "the day of \($0)" } ?? "race day")"
        case .longestRun: "Long run grows too fast"
        case .intensityDistribution: Self.intensityTitle(subject: kind.subject, isAboveLimit: kind.isAboveLimit)
        case .hardSessionSpacing: "Hard sessions too close together"
        case .hardSessionsPerMicro: "Too many hard sessions in a micro-cycle"
        case .weekdayPreference: Self.weekdayTitle(subject: kind.subject)
        }
    }

    /// The value behind it, against its limit.
    var detail: String {
        func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0))) }
        func decimal(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) }
        func percent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(0))) }
        let extreme = kind.isAboveLimit ? "up to" : "down to"
        return switch rule {
        case .tsbBand: "TSB \(extreme) \(number(worstValue)), limit \(number(limit))"
        case .raceDayTSB: "TSB \(number(worstValue)), aim for \(kind.isAboveLimit ? "at most" : "at least") \(number(limit))"
        case .monotony: "Monotony \(extreme) \(decimal(worstValue)), limit \(decimal(limit))"
        case .strain: "Above \(percent(worstValue)) of the days before it, limit \(percent(limit))"
        case .longestRun: "\(percent(worstValue)) longer than the longest run before it, limit \(percent(limit))"
        case .intensityDistribution:
            "\(percent(worstValue)) of the micro-cycle's time, \(kind.isAboveLimit ? "at most" : "at least") \(percent(limit))"
        case .hardSessionSpacing: Self.spacingDetail(days: Int(worstValue), limit: Int(limit))
        case .hardSessionsPerMicro:
            "\(number(worstValue)) hard \(worstValue == 1 ? "session" : "sessions"), at most \(number(limit))"
        case .weekdayPreference: Self.weekdayDetail(subject: kind.subject, value: worstValue, limit: limit)
        }
    }

    /// Which share a ``PlanRule/intensityDistribution`` finding is about, from its `subject` (`intensity.high`, `speed.max`).
    static func intensityTitle(subject: String?, isAboveLimit: Bool) -> String {
        let name: String? = switch subject {
        case "intensity.veryLow": "recovery running"
        case "intensity.low": "easy running"
        case "intensity.medium": "moderate running"
        case "intensity.high": "hard running"
        case "speed.slow": "slow running"
        case "speed.moderate": "tempo running"
        case "speed.fast": "threshold running"
        case "speed.max": "maximal running"
        default: nil
        }
        guard let name else { return PlanRule.intensityDistribution.displayName }
        return "\(isAboveLimit ? "Too much" : "Too little") \(name)"
    }

    /// How far apart two hard sessions are, against the fewest days there should be.
    static func spacingDetail(days: Int, limit: Int) -> String {
        let apart = switch days {
        case 0: "Two on the same day"
        case 1: "1 day apart"
        default: "\(days) days apart"
        }
        return "\(apart), at least \(limit) \(limit == 1 ? "day" : "days") wanted"
    }

    /// What a ``PlanRule/weekdayPreference`` finding with `subject` breaks, in a few words.
    static func weekdayTitle(subject: String?) -> String {
        if let type = runType(in: subject) { return "\(type.displayName) run on a day that doesn't allow it" }
        return switch subject {
        case "unavailableDay": "Run on a day you can't run"
        case "longRunPart": "Long run on a day with no time for it"
        case "runsPerDay": "More runs in a day than you want"
        default: PlanRule.weekdayPreference.displayName
        }
    }

    /// Why, against the athlete's running days.
    static func weekdayDetail(subject: String?, value: Double, limit: Double) -> String {
        if let type = runType(in: subject) { return "Your running days don't allow \(type.displayName.lowercased()) runs then" }
        return switch subject {
        case "unavailableDay": "It is not one of your running days"
        case "longRunPart": "No part of that day is marked for a long run"
        case "runsPerDay": "\(Int(value)) runs, you want at most \(Int(limit))"
        default: "It doesn't fit your running days"
        }
    }

    /// The run type of a `runType.<type>` subject.
    private static func runType(in subject: String?) -> RunType? {
        guard let subject, subject.hasPrefix("runType.") else { return nil }
        return RunType(rawValue: String(subject.dropFirst("runType.".count)))
    }

    /// "8 Dec", or "8 – 15 Dec" for days in a row.
    func days(calendar: Calendar, locale: Locale = .current) -> String {
        if calendar.isDate(firstDay, inSameDayAs: lastDay) {
            return firstDay.formatted(
                Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                    .day().month(.abbreviated)
            )
        }
        return (firstDay..<lastDay).formatted(
            Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                .day().month(.abbreviated)
        )
    }

    /// Whether `date` is one of the issue's days.
    func covers(_ date: Date, calendar: Calendar) -> Bool {
        let day = calendar.startOfDay(for: date)
        return day >= calendar.startOfDay(for: firstDay) && day <= calendar.startOfDay(for: lastDay)
    }
}
