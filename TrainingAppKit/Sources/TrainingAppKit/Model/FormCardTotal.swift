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
    /// The sport whose distance it is, which heads the distance total; `nil` for the other totals.
    var sportName: String? = nil
    /// Whether ``done`` includes an estimate (MVP2-8): written like any other value, VoiceOver says "estimated".
    var isDoneEstimated = false
    /// The same for ``planned``.
    var isPlannedEstimated = false
    /// `false` while the micro-cycle's days aren't loaded: ``done`` and ``planned`` then say nothing.
    var isLoaded = true

    var id: Kind { kind }

    var title: String {
        switch kind {
        case .distance: sportName ?? "Distance"
        case .time: "Time"
        case .load: "Load"
        }
    }

    /// How much of the plan is done, at most all of it; `nil` when nothing is planned.
    var fraction: Double? {
        isLoaded && planned > 0 ? min(max(done / planned, 0), 1) : nil
    }

    func doneText(locale: Locale = .current) -> String {
        isLoaded ? text(done, locale: locale) : "–"
    }

    func plannedText(locale: Locale = .current) -> String {
        guard isLoaded else { return "not loaded" }
        return planned > 0 ? "of \(text(planned, locale: locale)) planned" : "none planned"
    }

    /// What VoiceOver says: the units written out, and which distance it is.
    func spokenText(locale: Locale = .current) -> String {
        let name = kind == .distance ? "\(sportName ?? "Main sport") distance" : title
        guard isLoaded else { return "\(name): not loaded" }
        let spokenDone = EstimateMarker.spoken(spoken(done, locale: locale), isEstimated: isDoneEstimated)
        guard planned > 0 else { return "\(name): \(spokenDone), none planned" }
        let spokenPlanned = EstimateMarker.spoken(spoken(planned, locale: locale), isEstimated: isPlannedEstimated)
        return "\(name): \(spokenDone) of \(spokenPlanned) planned"
    }

    private func text(_ value: Double, locale: Locale) -> String {
        switch kind {
        case .distance:
            // Nothing as a road distance, so that it reads "0 m" and not "0 cm".
            Measurement(value: value, unit: UnitLength.meters)
                .formatted(.measurement(width: .abbreviated, usage: value > 0 ? .general : .road).locale(locale))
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
