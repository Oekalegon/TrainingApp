import Foundation
import TrainingCore

/// What the form card shows (IOS-104, see `docs/design/ios-redesign.md`): the form on one day, the form graph, and
/// on the week screen the totals of the micro-cycle shown.
struct FormCard: Equatable, Sendable {
    /// The graph, whose window holds ``shownPeriod``.
    let graph: FormGraph
    /// The first to the last day of the micro-cycle shown.
    let shownPeriod: ClosedRange<Date>
    /// The day whose figures head the card: today while the micro-cycle shown holds it, otherwise its last day.
    let figuresDay: Date
    /// Done against planned for the micro-cycle shown.
    let totals: FormCardTotals

    /// The figures of ``figuresDay``; `nil` when it has none.
    var figures: FormGraphDay? {
        graph.days.first { $0.day == figuresDay }
    }

    /// Whether the card shows the form, its figures and graph: not without a single day of form data, nor while the
    /// days aren't loaded. It then holds only ``totals``.
    var showsForm: Bool {
        !graph.days.isEmpty
    }

    /// What VoiceOver says when ``figures`` is `nil`: that there are none is only known once the days are loaded.
    var missingFiguresText: String {
        graph.coversWindow ? "No figures" : "Not loaded"
    }

    /// The heading above the zone's name: which day the figures are of, and whether they are still to come.
    func title(locale: Locale = .current) -> String {
        guard figuresDay != graph.today else { return "Form today" }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = graph.timeZone
        var style = Date.FormatStyle(locale: locale, timeZone: graph.timeZone).day().month(.abbreviated)
        // The year is only said when it isn't this one.
        if !calendar.isDate(figuresDay, equalTo: graph.today, toGranularity: .year) { style = style.year() }
        let day = figuresDay.formatted(style)
        return figuresDay > graph.today ? "Expected form on \(day)" : "Form on \(day)"
    }

    /// A form value, with its sign.
    static func formText(_ form: Double, locale: Locale = .current) -> String {
        // Adding zero turns a rounded "-0" into zero.
        (form.rounded() + 0).formatted(.number.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false)).locale(locale))
    }

    /// A fitness or fatigue value.
    static func loadText(_ value: Double, locale: Locale = .current) -> String {
        value.formatted(.number.precision(.fractionLength(0)).locale(locale))
    }

    /// The graph's window for a card that shows `shownPeriod`: the one around `today` while it holds the whole
    /// period, otherwise the same stretch of days around the period's first day, reaching on to the period's last
    /// day when the period is longer than that.
    static func window(showing shownPeriod: ClosedRange<Date>, asOf today: Date, calendar: Calendar) -> ClosedRange<Date> {
        let current = FormGraph.window(around: today, calendar: calendar)
        if current.contains(shownPeriod.lowerBound), current.contains(shownPeriod.upperBound) { return current }
        let around = FormGraph.window(around: shownPeriod.lowerBound, calendar: calendar)
        return around.lowerBound...max(around.upperBound, shownPeriod.upperBound)
    }
}
