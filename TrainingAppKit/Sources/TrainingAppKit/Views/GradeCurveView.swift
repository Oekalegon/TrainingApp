import Charts
import SwiftUI
import TrainingCore

/// Grade Curve (IOS-189): how grade-adjusted pace weighs a slope, the athlete's own scales of it and the weekly fits they
/// come from. Reached from Personal Information.
///
/// - The **curve** is the cost of a metre on a slope against a flat one (1 on the flat). The standard curve is the same for
///   everyone; once two weekly fits agree, the athlete's own is drawn next to it.
/// - The **scales** stretch the standard curve's climb cost and descent saving. They are fitted from heart rate, with its
///   lag taken into account, and a scale stays at 0 % until there are 30 minutes on steep ground.
/// - Once a curve is in effect, grade-adjusted pace uses it from that day on: the pace card, the splits, the forecasts and
///   the pace bouts of the intensity classification. A run keeps the curve of its own day.
struct GradeCurveView: View {
    @State var viewModel: GradeCurveViewModel

    var body: some View {
        List {
            Section {
                Text(viewModel.statusText())
            }
            if let latest = viewModel.latest {
                curveSection
                scaleSection(
                    "Uphill Scale", points: viewModel.uphillScales, scale: latest.uphillScale,
                    seconds: latest.uphillSeconds, steep: "climbs",
                    footer: "How much more the standard curve's cost of a climb is for you. A fit needs 30 minutes above +4 %.")
                scaleSection(
                    "Downhill Scale", points: viewModel.downhillScales, scale: latest.downhillScale,
                    seconds: latest.downhillSeconds, steep: "descents",
                    footer: "How much of the standard curve's saving on a descent you get. A fit needs 30 minutes below −4 %.")
                Section {
                    LabeledContent("Date", value: latest.date.formatted(date: .abbreviated, time: .omitted))
                    LabeledContent("Runs", value: "\(latest.runCount)")
                    LabeledContent("Heart Rate Follows Effort", value: GradeCurveViewModel.lagText(latest))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Heart rate follows effort")
                        .accessibilityValue(GradeCurveViewModel.spokenLagText(latest))
                    LabeledContent("Better Than Standard", value: latest.isBetter ? "Yes" : "No")
                    if let error = GradeCurveViewModel.errorText(latest) {
                        LabeledContent("Heart Rate Error", value: error)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Heart rate error, your curve against the standard one")
                            .accessibilityValue(GradeCurveViewModel.errorText(latest, spoken: true) ?? error)
                    }
                } header: {
                    Text("Latest Fit")
                } footer: {
                    Text("Judged on runs held back from the fit. Your own curve is only used when it predicts their heart rate clearly better, and after two fits in a row agree.")
                }
            }
        }
        .navigationTitle(MoreRoute.gradeCurve.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private var curveSection: some View {
        let curves = viewModel.curves()
        return Section {
            Chart {
                ForEach(curves.standard) { point in
                    LineMark(x: .value("Grade", point.x), y: .value("Cost", point.value), series: .value("Curve", "Standard"))
                        .foregroundStyle(by: .value("Curve", "Standard"))
                }
                ForEach(curves.personal) { point in
                    LineMark(x: .value("Grade", point.x), y: .value("Cost", point.value), series: .value("Curve", "Yours"))
                        .foregroundStyle(by: .value("Curve", "Yours"))
                }
            }
            .chartForegroundStyleScale(["Standard": Color.secondary, "Yours": WorkoutColors.power])
            .chartLegend(position: .bottom)
            .chartXAxisLabel("Grade (%)")
            .chartYAxisLabel("Cost against flat")
            .frame(height: 180)
            .accessibilityElement()
            .accessibilityLabel("Cost of a slope against flat ground, the standard curve and yours")
            .accessibilityValue(spokenCurve)
        } header: {
            Text("Cost of a Slope")
        } footer: {
            Text("The two lines are the same until your own curve takes effect.")
        }
    }

    /// A few points of the curve in use, in words, for VoiceOver.
    private var spokenCurve: String {
        let current = viewModel.current()
        let standard = StandardGradeCostModel()
        func factor(_ model: some GradeCostModel, _ grade: Double) -> String {
            model.costFactor(atGrade: grade).formatted(.number.precision(.fractionLength(2)))
        }
        return "At a 10 percent climb the standard curve costs \(factor(standard, 0.10)) times a flat metre, yours \(factor(current, 0.10)). At a 9 percent descent, \(factor(standard, -0.09)) and \(factor(current, -0.09))."
    }

    @ViewBuilder
    private func scaleSection(
        _ title: String, points: [GradeCurveViewModel.Point], scale: Double, seconds: TimeInterval, steep: String,
        footer: String
    ) -> some View {
        Section {
            let enough = GradeCurveViewModel.hasEnoughSteepTime(seconds)
            LabeledContent("Latest", value: enough ? GradeCurveViewModel.scaleText(scale) : "Not fitted yet")
            LabeledContent("Time on \(steep)", value: "\(GradeCurveViewModel.minutesText(seconds)) of 30")
            if points.count > 1 {
                Chart(points) { point in
                    LineMark(x: .value("Week", Date(timeIntervalSinceReferenceDate: point.x)), y: .value(title, point.value))
                        .foregroundStyle(WorkoutColors.power)
                    PointMark(x: .value("Week", Date(timeIntervalSinceReferenceDate: point.x)), y: .value(title, point.value))
                        .foregroundStyle(WorkoutColors.power)
                        .symbolSize(20)
                }
                .chartYScale(domain: PersonalGradeCostModel.scaleRange)
                .frame(height: 110)
                .accessibilityElement()
                .accessibilityLabel(GradeCurveViewModel.scaleSummary(title, points))
            }
        } header: {
            Text(title)
        } footer: {
            Text(footer)
        }
    }
}
