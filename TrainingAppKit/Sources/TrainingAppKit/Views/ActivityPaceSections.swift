import SwiftUI
import TrainingCore

/// The pace card with its best efforts and, for a hilly run, the grade-adjusted pace, then the splits card, as the sections
/// of the activity screen's list (IOS-138, IOS-133).
///
/// A view of its own, not a `@ViewBuilder` function of ``ActivityDetailView``: a function's result type is spelled out in full
/// inside the list's content type, and that type got so large that building it overflowed the main thread's stack on a device,
/// in the Swift runtime's type decoding. A named view keeps the list's type short.
struct ActivityPaceSections: View {
    let viewModel: ActivityDetailViewModel
    let measure: ActivityPaceMeasure
    let sport: Sport
    /// The average as the details grid writes it, so the card and the grid agree.
    let averageText: String?
    /// The best effort whose span the pace chart highlights.
    @Binding var highlightedEffort: BestEffortDistance?
    /// Opens the pace detail screen.
    let showDetail: () -> Void

    var body: some View {
        Section {
            let efforts = viewModel.bestEffortRows(sport: sport, measure: measure)
            // The best efforts and the grade-adjusted pace continue the pace chart's card: no line between them.
            let continues = !efforts.isEmpty || viewModel.gradeAdjusted != nil
            ActivityPaceCard(
                viewModel: viewModel, measure: measure, averageText: averageText,
                highlight: efforts.first { $0.id == highlightedEffort }, onSelect: showDetail)
                .listRowInsets(.bottom, continues ? ActivityBarsTimeChart.rowInsetToTable : nil)
                .listRowSeparator(continues ? .hidden : .automatic, edges: .bottom)
            if !efforts.isEmpty {
                ActivityBestEffortsView(rows: efforts, measure: measure, highlighted: $highlightedEffort)
                    // Each row is one line of distance, time, bar and pace: at larger sizes no room is left for
                    // the bars.
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .listRowSeparator(.hidden, edges: .top)
                    .listRowInsets(.top, ActivityBarsTimeChart.rowInsetToTable)
                    .listRowSeparator(.hidden, edges: .bottom)
                    .listRowInsets(.bottom, viewModel.gradeAdjusted == nil ? nil : ActivityBarsTimeChart.rowInsetToTable)
            }
            // The grade-adjusted pace of a hilly run, after the best efforts (IOS-133).
            if let gradeAdjusted = viewModel.gradeAdjusted {
                Button(action: showDetail) {
                    ActivityGradeAdjustedChart(viewModel: viewModel, gradeAdjusted: gradeAdjusted, measure: measure)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows the \(measure.style == .pace ? "pace" : "speed") in large, its splits and histogram")
                .listRowSeparator(.hidden, edges: .top)
                .listRowInsets(.top, ActivityBarsTimeChart.rowInsetToTable)
            }
        } header: {
            ActivityDetailSectionTitle(measure.style == .pace ? "Pace" : "Speed")
        }
        // The splits on the same axis, a section of their own (IOS-138).
        if !viewModel.paceSplits(measure: measure).isEmpty {
            Section {
                ActivitySplitsCard(viewModel: viewModel, measure: measure, onSelect: showDetail)
            } header: {
                ActivityDetailSectionTitle("Splits")
            }
        }
    }
}

/// A section title with a chevron after it, for a card that opens a detail screen.
struct ActivityDetailSectionTitle: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
            Image(systemName: "chevron.right").appFont(.caption.weight(.semibold)).accessibilityHidden(true)
        }
    }
}

/// The planned workout's step bars over time, above their table (IOS-141); nothing when none was recorded with a distance.
/// A view of its own for the reason ``ActivityPaceSections`` is.
struct ActivityStepBars: View {
    let viewModel: ActivityDetailViewModel
    let comparison: ActivityPlanComparison
    let measure: ActivityPaceMeasure
    /// The step whose span is highlighted, from the table under the bars.
    let highlightedStep: Int?
    /// Between the planned workout card, its step bars and their table.
    let spacing: CGFloat
    /// Told the step whose bar was clicked; `nil` where the bars aren't clicked.
    var onSelectStep: ((Int) -> Void)? = nil

    var body: some View {
        let bars = ActivityBar.make(
            steps: comparison.steps, spans: viewModel.chartData.steps, measure: measure,
            slowestShown: viewModel.chartData.plottedPaceDomain(in: measure)
                .map { ActivityBar.slowestShown($0, measure: measure) } ?? -.infinity)
        if !bars.isEmpty {
            let titles = Dictionary(uniqueKeysWithValues: comparison.steps.map { step in
                (step.id, step.repeatText.map { "\(step.title) \($0)" } ?? step.title)
            })
            ActivityBarsTimeChart(
                viewModel: viewModel, bars: bars, measure: measure, label: "Steps",
                spokenValue: bars.map { "\(titles[$0.id] ?? ""): \(measure.text($0.value))" }.joined(separator: ", "),
                stackSpacing: spacing,
                highlight: highlightedStep.flatMap { id in
                    comparison.span(ofStep: id, in: viewModel.chartData.steps).map { (id, $0, titles[id] ?? "step") }
                },
                onSelectBar: onSelectStep)
        }
    }
}
