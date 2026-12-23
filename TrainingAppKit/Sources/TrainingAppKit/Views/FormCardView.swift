import SwiftUI
import TrainingCore

/// The form card (IOS-104, see `docs/design/ios-redesign.md`): the zone and form of one day with fitness and
/// fatigue, the form graph, and the micro-cycle's distance, time and load against the plan. Without form data only the
/// totals are left (``FormCard/showsForm``).
struct FormCardView: View {
    let card: FormCard
    /// Whether the micro-cycle's totals are shown: not on the Dashboard (IOS-110), which shows the form alone.
    var showsTotals = true
    /// Called when the form and its graph are tapped, to show time in zone and the values per day (IOS-108); `nil` makes
    /// them plain.
    var onSelect: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if card.showsForm {
                formAndGraph
                if showsTotals { Divider() }
            }
            if showsTotals {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(card.totals.all) { total($0, wraps: false) }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(card.totals.all) { total($0, wraps: true) }
                    }
                }
            } else if !card.showsForm {
                Text("No form yet")
                    .foregroundStyle(.secondary)
            }
        }
        .cardStyle(.filled)
    }

    @ViewBuilder
    private var formAndGraph: some View {
        let content = VStack(alignment: .leading, spacing: 12) {
            formHeader
            FormGraphView(graph: card.graph, shownPeriod: card.shownPeriod)
        }
        if let onSelect {
            Button(action: onSelect) { content.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Shows time in zone and the values per day")
        } else {
            content
        }
    }

    /// The zone and form, with fitness and fatigue: beside each other while they fit; at large text sizes below each
    /// other. The last choice is taken also when it doesn't fit, so only there may the texts wrap.
    private var formHeader: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: 16) {
                form.fixedSize()
                Spacer(minLength: 0)
                HStack(spacing: 16) { fitnessAndFatigue(alignment: .trailing) }.fixedSize()
            }
            VStack(alignment: .leading, spacing: 8) {
                form.fixedSize()
                HStack(spacing: 16) { fitnessAndFatigue(alignment: .trailing) }.fixedSize()
            }
            VStack(alignment: .leading, spacing: 8) {
                form
                fitnessAndFatigue(alignment: .leading)
            }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 2) {
            caption(card.title())
            if let figures = card.figures {
                // The zone is named, so that its colour isn't the only sign.
                Text("\(Text(figures.zone.label).foregroundStyle(figures.zone.color)) \(FormCard.formText(figures.form))")
                    .appFont(.title.bold())
            } else {
                Text("–")
                    .appFont(.title.bold())
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.title())
        .accessibilityValue(card.figures.map { "\($0.zone.label), \(FormCard.formText($0.form))" } ?? card.missingFiguresText)
    }

    @ViewBuilder
    private func fitnessAndFatigue(alignment: HorizontalAlignment) -> some View {
        value("Fitness", card.figures?.fitness, alignment: alignment)
        value("Fatigue", card.figures?.fatigue, alignment: alignment)
    }

    private func value(_ name: String, _ value: Double?, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            caption(name)
            Text(value.map { FormCard.loadText($0) } ?? "–")
                .appFont(.headline.monospacedDigit())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(value.map { FormCard.loadText($0) } ?? card.missingFiguresText)
    }

    /// - Parameter wraps: Whether the texts may take another line; side by side they keep their width, so that
    ///   `ViewThatFits` sees when they don't fit.
    private func total(_ total: FormCardTotal, wraps: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            caption(total.title)
            Text(total.doneText())
                .appFont(.title3.bold().monospacedDigit())
                .fixedSize(horizontal: !wraps, vertical: false)
            caption(total.plannedText())
                .fixedSize(horizontal: !wraps, vertical: false)
            ProgressBarView(fraction: total.fraction)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(total.spokenText())
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .appFont(.caption)
            .foregroundStyle(.secondary)
    }
}
