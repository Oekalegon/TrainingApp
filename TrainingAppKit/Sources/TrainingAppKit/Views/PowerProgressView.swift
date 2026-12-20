import Charts
import SwiftUI
import TrainingCore

/// Power Progress (IOS-188): the threshold power, the threshold per kilogram of body mass (when Health has one), the
/// power at the top of heart-rate zone 2 and, for running, the watts per metre a second, a point a week over about half
/// a year. Reached from Personal Information.
///
/// - The **threshold power** is the one the estimates chose each week; the app writes a new dated threshold when it has
///   moved more than 3 % for two weeks (IOS-187).
/// - The **threshold per kilogram** is the same threshold over the body mass of each week's day; without a body mass the
///   graph is left out and a line says why.
/// - The **speed at easy effort** (running) is the speed-against-heart-rate line read at the top of zone 2 (IOS-189).
///   Apple's watts come from pace and body mass, so only this one and the per-kilogram graphs follow fitness.
/// - The **aerobic line** is the heart-rate line's power at the top of zone 2, with a per-kilogram version.
/// - **Watts per m/s** is the running economy, with a per-kilogram version. It should stay fairly flat; a change points
///   at a new watch or new shoes.
struct PowerProgressView: View {
    @State var viewModel: PowerProgressViewModel

    var body: some View {
        List {
            Section {
                Picker("Sport", selection: $viewModel.sport) {
                    ForEach(PowerProgressViewModel.sports, id: \.self) { Text($0.displayName).tag($0) }
                }
                if viewModel.sources.count > 1 {
                    Picker("Power From", selection: $viewModel.source) {
                        ForEach(viewModel.sources, id: \.self) { Text($0.displayName).tag($0) }
                    }
                }
            }
            if viewModel.loadFailed {
                Section { Text("The progress couldn't be read. Try again later.").foregroundStyle(.secondary) }
            } else if !viewModel.hasData {
                Section {
                    Text(viewModel.isLoading ? "Reading…" : "Not enough steady runs yet. The graphs fill in as you run with power and heart rate.")
                        .foregroundStyle(.secondary)
                }
            } else {
                graph("Threshold Power", viewModel.threshold, unit: "W", spoken: "watts",
                      footer: "The threshold the estimates chose each week.")
                graph("Threshold per Kilogram", viewModel.thresholdPerKilogram, unit: "W/kg", spoken: "watts per kilogram",
                      decimals: 2, footer: "The threshold over your body mass from Apple Health on each day.")
                if viewModel.lacksBodyMass {
                    Section {
                        Text("The per-kilogram graphs need your body mass. Allow it for Training in Apple Health, and keep it up to date.")
                            .foregroundStyle(.secondary)
                    }
                }
                if viewModel.sport == .running {
                    graph("Speed at Easy Effort", viewModel.aerobicSpeed, unit: "km/h", spoken: "kilometres an hour",
                          decimals: 1,
                          footer: "How fast you run on flat ground at the top of heart-rate zone 2. It rises as you get fitter, whatever your weight or watch. Cold weather and tired legs lower it.")
                }
                graph("Aerobic Power", viewModel.aerobic, unit: "W", spoken: "watts",
                      footer: "The power at the top of heart-rate zone 2. Apple works watts out from your pace and weight, so losing weight lowers them.")
                graph("Aerobic Power per Kilogram", viewModel.aerobicPerKilogram, unit: "W/kg", spoken: "watts per kilogram",
                      decimals: 2, footer: "The same over your body mass from Apple Health on each day.")
                if viewModel.sport == .running {
                    graph("Watts per m/s", viewModel.economy, unit: "W per m/s", spoken: "watts per metre a second",
                          decimals: 1,
                          footer: "Apple's running power on flat ground per metre a second. It follows your weight, so a lighter you shows fewer watts.")
                    graph("Watts per m/s per Kilogram", viewModel.economyPerKilogram, unit: "W/kg per m/s",
                          spoken: "watts per kilogram and metre a second", decimals: 2,
                          footer: "The same over your body mass. A change points at a new watch or shoes, not at your weight.")
                }
            }
        }
        .navigationTitle(MoreRoute.powerProgress.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task(id: "\(viewModel.sport.displayName)-\(viewModel.source.rawValue)") { await viewModel.load() }
    }

    @ViewBuilder
    private func graph(
        _ title: String, _ points: [PowerProgressViewModel.Point], unit: String, spoken: String, decimals: Int = 0,
        footer: String
    ) -> some View {
        if !points.isEmpty {
            Section {
                if let last = points.last {
                    let value = last.value.formatted(.number.precision(.fractionLength(decimals)))
                    LabeledContent("Now", value: "\(value) \(unit)")
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Now")
                        .accessibilityValue("\(value) \(spoken)")
                }
                Chart(points) { point in
                    LineMark(x: .value("Week", point.date), y: .value(title, point.value))
                        .foregroundStyle(WorkoutColors.power)
                        .interpolationMethod(.monotone)
                    PointMark(x: .value("Week", point.date), y: .value(title, point.value))
                        .foregroundStyle(WorkoutColors.power)
                        .symbolSize(points.count > 1 ? 20 : 60)
                }
                .chartYScale(domain: Self.domain(points))
                .frame(height: 140)
                .accessibilityElement()
                .accessibilityLabel(PowerProgressViewModel.summary(title, points, unit: spoken, decimals: decimals))
            } header: {
                Text(title)
            } footer: {
                Text(footer)
            }
        }
    }

    /// The y-axis range of a graph: the values with a tenth of their spread above and below, not down from zero, so a
    /// few percent of change is visible.
    private static func domain(_ points: [PowerProgressViewModel.Point]) -> ClosedRange<Double> {
        let values = points.map(\.value)
        guard let low = values.min(), let high = values.max() else { return 0...1 }
        let pad = max((high - low) * 0.1, high * 0.02)
        return (low - pad)...(high + pad)
    }
}
