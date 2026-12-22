import Charts
import SwiftUI
import TrainingCore

extension ActivityPlanComparison {
    /// "94 %", a share as the card writes it.
    static func percentText(_ share: Double) -> String {
        share.formatted(.percent.precision(.fractionLength(0)))
    }
}

/// The planned workout card of the activity screen (IOS-126): the plan's figures against what was done with the
/// difference, then how much of it was completed and how long was spent on target. Tapping it pushes
/// ``ActivityPlanDetailScreen`` (through `onSelect`).
struct ActivityPlanCard: View {
    let comparison: ActivityPlanComparison
    var onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 10) {
                Text(comparison.workoutName).appFont(.title3.weight(.semibold)).foregroundStyle(Color.accentColor)
                if !comparison.figures.isEmpty { figures }
                if comparison.isScored { scores }
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows each step of the plan against what was done")
    }

    /// One row of three figures per measure, in the columns and font of the other cards' metrics: Planned, Done and the
    /// Difference with its share of the plan after the unit.
    private var figures: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(comparison.figures) { figure in
                ActivityFigureColumns(columns: 3) {
                    let planned = ActivityFigure.split(figure.planned)
                    let difference = ActivityFigure.split(figure.difference)
                    ActivityFigure(label: "Planned", value: planned.value, unit: planned.unit,
                                   valueColor: figure.isPlannedEstimated ? .secondary : color(of: figure))
                    ActivityFigure(label: "Done", value: figure.done, valueColor: color(of: figure))
                    ActivityFigure(label: "Difference", value: difference.value,
                                   unit: [difference.unit, figure.relativeDifference].compactMap { $0 }.joined(separator: " "),
                                   valueColor: .secondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(figure.label)
                .accessibilityValue("Planned \(EstimateMarker.spoken(figure.planned, isEstimated: figure.isPlannedEstimated)), done \(figure.done), difference \(figure.difference), \(figure.relativeDifference) of the plan")
            }
        }
    }

    /// The color the activity's details give the figure: duration and distance each have their own.
    private func color(of figure: ActivityPlanComparison.Figure) -> Color {
        figure.kind == .duration ? WorkoutColors.duration : WorkoutColors.distance
    }

    private var scores: some View {
        ActivityFigureColumns {
            if let completed = comparison.completed { figure("Completed", ActivityPlanComparison.percentText(completed)) }
            if let onTarget = comparison.onTarget { figure("On Target", ActivityPlanComparison.percentText(onTarget)) }
        }
    }

    private func figure(_ label: String, _ text: String) -> some View {
        ActivityFigure(label: label, value: text, font: .title3)
    }
}

/// The planned workout detail screen (IOS-126): the heart rate and pace charts stay at the top while one row per step
/// scrolls under them; tapping a step row highlights that step's span in the charts and fades the rest.
struct ActivityPlanDetailScreen: View {
    let viewModel: ActivityDetailViewModel
    let comparison: ActivityPlanComparison
    /// How the pace chart measures the sport, or `nil` for a sport without a pace.
    let measure: ActivityPaceMeasure?
    /// Unlinks the activity from the plan; `nil` when it is not linked to one.
    var onUnlink: (() -> Void)? = nil
    @State private var highlightedStepID: Int?

    var body: some View {
        List {
            Section {
                ActivityFigureColumns {
                    if let completed = comparison.completed { figure("Completed", ActivityPlanComparison.percentText(completed)) }
                    if let onTarget = comparison.onTarget { figure("On Target", ActivityPlanComparison.percentText(onTarget)) }
                }
                if !comparison.isScored {
                    Text("The Watch recorded no steps for this workout, so there is nothing to score.")
                        .appFont(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Steps") {
                ForEach(comparison.steps) { step in
                    StepRowView(step: step, measure: measure, isHighlighted: step.recordedStepID != nil && step.recordedStepID == highlightedStepID)
                        .contentShape(Rectangle())
                        .onTapGesture { toggle(step.recordedStepID) }
                        .modifier(HighlightsStep(isEnabled: step.recordedStepID != nil))
                }
                if let after = comparison.afterPlan {
                    AfterPlanRowView(after: after, measure: measure, isHighlighted: after.recordedStepID == highlightedStepID)
                        .contentShape(Rectangle())
                        .onTapGesture { toggle(after.recordedStepID) }
                        .modifier(HighlightsStep(isEnabled: true))
                }
            }
            if let onUnlink {
                Section {
                    Button(role: .destructive, action: onUnlink) {
                        Label("Unlink from Planned Workout", systemImage: "link").appFont(.subheadline)
                    }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { pinnedCharts }
        .detailScreenTitle("Planned Workout")
        // The picked id is the recorded step's, the after-plan row's included.
        .reportsPanelHighlight(viewModel.chartData.steps.first { $0.id == highlightedStepID }.map { $0.start...max($0.start, $0.end) })
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func toggle(_ id: Int?) {
        guard let id else { return }
        highlightedStepID = highlightedStepID == id ? nil : id
    }

    private func figure(_ label: String, _ text: String) -> some View {
        ActivityFigure(label: label, value: text, font: .title2)
    }

    /// Whether there is a chart to pin: heart rate, or pace for a sport that has one.
    private var hasCharts: Bool {
        viewModel.heartRate != nil || (viewModel.chartData.hasPace && measure != nil)
    }

    /// The charts that stay in view above the steps; nothing without a chart.
    @ViewBuilder
    private var pinnedCharts: some View {
        if hasCharts { chartStack }
    }

    private var chartStack: some View {
        VStack(spacing: 4) {
            if let heartRate = viewModel.heartRate {
                Chart {
                    ActivityStepMarks(steps: viewModel.chartData.steps, highlightedID: highlightedStepID)
                    ActivityHeartRateLineMarks(heartRate: heartRate)
                }
                .chartXScale(domain: 0...max(heartRate.duration, 1))
                .chartYScale(domain: heartRate.yDomain)
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(height: 64)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Heart rate over time")
                .accessibilityValue(ActivityHeartRateChart.spokenSummary(of: viewModel.chartData, highlightedStepID: highlightedStepID))
            }
            if viewModel.chartData.hasPace, let measure {
                Chart {
                    ActivityStepMarks(steps: viewModel.chartData.steps, highlightedID: highlightedStepID)
                    ActivityPaceLineMarks(data: viewModel.chartData, measure: measure)
                }
                .chartXScale(domain: 0...max(viewModel.chartData.duration, 1))
                .chartYScale(domain: viewModel.chartData.plottedPaceDomain(in: measure) ?? 0...1)
                .chartXAxis { activityTimeAxis(duration: viewModel.chartData.duration) }
                .chartYAxis(.hidden)
                .activityChartSizing(height: 80)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(measure.style == .pace ? "Pace" : "Speed") over time")
                .accessibilityValue(measure.spokenSummary(of: viewModel.chartData, highlightedStepID: highlightedStepID))
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(.regularMaterial)
    }
}

/// Makes a row that highlights its step in the charts a button for VoiceOver; a row with no recorded step is left as text.
private struct HighlightsStep: ViewModifier {
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if isEnabled {
            content
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Highlights this step in the charts")
        } else {
            content
        }
    }
}

/// A planned step with what was done in it and how well it was followed.
private struct StepRowView: View {
    let step: ActivityPlanComparison.StepRow
    let measure: ActivityPaceMeasure?
    let isHighlighted: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(step.title).appFont(.headline)
                if let repeatText = step.repeatText {
                    Text(repeatText).appFont(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(step.goal).monospacedDigit().foregroundStyle(.secondary)
            }
            if let target = step.target {
                Label(target, systemImage: step.targetSymbol ?? "target").appFont(.subheadline).foregroundStyle(.secondary)
            }
            if step.isSkipped {
                Text("Skipped").appFont(.subheadline).foregroundStyle(.orange)
            } else if let actual = step.actual {
                Text(Self.doneText(actual, measure: measure)).appFont(.subheadline).monospacedDigit()
            }
            if step.completed != nil || step.onTarget != nil {
                HStack(spacing: 16) {
                    if let completed = step.completed {
                        Text("Completed \(ActivityPlanComparison.percentText(completed))")
                    }
                    if let onTarget = step.onTarget {
                        Text("On target \(ActivityPlanComparison.percentText(onTarget))")
                    }
                }
                .appFont(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .padding(.vertical, 2)
        .listRowBackground(isHighlighted ? Color.accentColor.opacity(0.18) : nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }

    /// "7:52 · 802 m · 152 bpm · 6:32 /km".
    static func doneText(_ actual: WorkoutStepActual, measure: ActivityPaceMeasure?) -> String {
        [actual.duration, actual.distance, actual.averageHeartRate.map { "\($0) bpm" }, actual.paceText(in: measure)]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

/// The stretch after the plan: shown with the steps, not scored.
private struct AfterPlanRowView: View {
    let after: WorkoutAfterPlanCard
    let measure: ActivityPaceMeasure?
    let isHighlighted: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("After the Plan").appFont(.headline)
                Spacer()
                Text("not scored").appFont(.caption).foregroundStyle(.secondary)
            }
            Text(StepRowView.doneText(after.actual, measure: measure)).appFont(.subheadline).monospacedDigit()
        }
        .padding(.vertical, 2)
        .listRowBackground(isHighlighted ? Color.accentColor.opacity(0.18) : nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }
}

/// The planned workout card of a done activity with its step bars, steps table and Matched Workouts (IOS-126, IOS-134,
/// IOS-141), as the activity screen has them in one row, so no list separator or margins come between them. The Mac's
/// Summary tab uses it too.
struct ActivityPlannedWorkoutBlock: View {
    let viewModel: ActivityDetailViewModel
    let comparison: ActivityPlanComparison
    /// How the sport's pace is measured, or `nil` for a sport without one.
    let measure: ActivityPaceMeasure?
    /// The template's earlier runs; `nil` for none.
    let progression: TemplateProgressResult?
    /// Opens the plan's detail screen.
    let onSelect: () -> Void
    @State private var highlightedStep: Int?
    @Environment(\.isInWorkoutInfoPanel) private var isInWorkoutInfoPanel

    private static let spacing: CGFloat = 8

    var body: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            ActivityPlanCard(comparison: comparison, onSelect: onSelect)
            // The planned steps against what was done, as the splits table is under its chart (IOS-141).
            if let measure, viewModel.chartData.hasPace {
                ActivityStepBars(
                    viewModel: viewModel, comparison: comparison, measure: measure, highlightedStep: highlightedStep,
                    spacing: Self.spacing,
                    onSelectStep: isInWorkoutInfoPanel
                        ? { highlightedStep = highlightedStep == $0 ? nil : $0 } : nil)
            }
            if !comparison.steps.isEmpty {
                ActivityIntervalsTable(
                    steps: comparison.steps, measure: measure,
                    // Without the bars there is nothing to highlight on.
                    shownStepIDs: measure != nil && viewModel.chartData.hasPace
                        ? Set(viewModel.chartData.steps.map(\.id)) : [],
                    highlighted: $highlightedStep)
            }
            // The same workout's earlier times, under the steps (IOS-134).
            if let progression { TemplateProgressSection(result: progression) }
        }
        // Another workout starts with nothing picked.
        .onChange(of: viewModel.activity.id) { highlightedStep = nil }
        // The Mac's map above the tabs shows the picked step too.
        .reportsPanelHighlight(highlightedStep.flatMap { comparison.span(ofStep: $0, in: viewModel.chartData.steps) })
    }
}
