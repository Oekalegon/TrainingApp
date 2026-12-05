import SwiftUI
import TrainingCore

/// The form card (IOS-104, see `docs/design/ios-redesign.md`): the zone and form of one day with fitness and
/// fatigue, the form graph, and the micro-cycle's distance, time and load against the plan.
struct FormCardView: View {
    let card: FormCard

    private static let barHeight: CGFloat = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Beside each other while they fit; at large text sizes below each other.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: 16) {
                    form
                    Spacer(minLength: 0)
                    fitnessAndFatigue
                }
                VStack(alignment: .leading, spacing: 8) {
                    form
                    fitnessAndFatigue
                }
            }
            FormGraphView(graph: card.graph, shownPeriod: card.shownPeriod)
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(card.totals.all) { total($0) }
                }
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(card.totals.all) { total($0) }
                }
            }
        }
        .cardStyle(.filled)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 2) {
            caption(card.title())
            if let figures = card.figures {
                // The zone is named, so that its colour isn't the only sign.
                Text("\(Text(figures.zone.label).foregroundStyle(figures.zone.color)) \(FormCard.formText(figures.form))")
                    .font(.title.bold())
            } else {
                Text("–")
                    .font(.title.bold())
                    .foregroundStyle(.secondary)
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.title())
        .accessibilityValue(card.figures.map { "\($0.zone.label), \(FormCard.formText($0.form))" } ?? "No figures")
    }

    private var fitnessAndFatigue: some View {
        HStack(spacing: 16) {
            value("Fitness", card.figures?.fitness)
            value("Fatigue", card.figures?.fatigue)
        }
        .fixedSize()
    }

    private func value(_ name: String, _ value: Double?) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            caption(name)
            Text(value.map { FormCard.loadText($0) } ?? "–")
                .font(.headline.monospacedDigit())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(value.map { FormCard.loadText($0) } ?? "No figure")
    }

    private func total(_ total: FormCardTotal) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            caption(total.title)
            Text(total.doneText())
                .font(.title3.bold().monospacedDigit())
                .lineLimit(1)
                .fixedSize()
            caption(total.plannedText())
                .lineLimit(1)
                .fixedSize()
            bar(total.fraction)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(total.spokenText())
    }

    /// How much of the plan is done; an empty track when nothing is planned.
    private func bar(_ fraction: Double?) -> some View {
        Capsule()
            .fill(Color.primary.opacity(0.18))
            .frame(height: Self.barHeight)
            .overlay(alignment: .leading) {
                GeometryReader { geometry in
                    Capsule()
                        .fill(Color.primary.opacity(0.9))
                        .frame(width: geometry.size.width * (fraction ?? 0))
                }
            }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}
