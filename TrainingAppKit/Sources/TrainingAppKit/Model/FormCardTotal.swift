import Foundation

/// One of the form card's totals (IOS-104).
struct FormCardTotal: Equatable, Sendable, Identifiable {
    enum Kind: CaseIterable, Sendable {
        case distance, time, load
    }

    let kind: Kind
    /// Metres, seconds or load points, by ``kind``.
    let done: Double
    /// The same for what is planned; zero when nothing is.
    let planned: Double

    var id: Kind { kind }

    var title: String {
        switch kind {
        case .distance: "Distance"
        case .time: "Time"
        case .load: "Load"
        }
    }

    /// How much of the plan is done, at most all of it; `nil` when nothing is planned.
    var fraction: Double? {
        planned > 0 ? min(max(done / planned, 0), 1) : nil
    }

    func doneText(locale: Locale = .current) -> String {
        text(done, locale: locale)
    }

    func plannedText(locale: Locale = .current) -> String {
        planned > 0 ? "of \(text(planned, locale: locale)) planned" : "none planned"
    }

    /// What VoiceOver says: the units written out, and which distance it is.
    func spokenText(locale: Locale = .current) -> String {
        let name = kind == .distance ? "Main sport distance" : title
        guard planned > 0 else { return "\(name): \(spoken(done, locale: locale)), none planned" }
        return "\(name): \(spoken(done, locale: locale)) of \(spoken(planned, locale: locale)) planned"
    }

    private func text(_ value: Double, locale: Locale) -> String {
        switch kind {
        case .distance:
            // As a road distance, so that nothing done reads as "0 m" and not "0 cm".
            Measurement(value: value, unit: UnitLength.meters)
                .formatted(.measurement(width: .abbreviated, usage: .road).locale(locale))
        case .time:
            Duration.seconds(value).formatted(.time(pattern: .hourMinute).locale(locale))
        case .load:
            value.formatted(.number.precision(.fractionLength(0)).locale(locale))
        }
    }

    private func spoken(_ value: Double, locale: Locale) -> String {
        switch kind {
        case .distance:
            Measurement(value: value, unit: UnitLength.meters).formatted(.measurement(width: .wide, usage: .road).locale(locale))
        case .time:
            Duration.seconds(value).formatted(.units(allowed: [.hours, .minutes], width: .wide).locale(locale))
        case .load:
            text(value, locale: locale)
        }
    }
}
