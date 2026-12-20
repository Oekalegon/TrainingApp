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
/// - The **best 10 km and 5 km pace** (running) is the fastest stretch of that distance inside any run of the last six
///   weeks (IOS-189), a plain measure that needs no power or heart rate.
/// - The **pace at easy effort** (running) is the speed-against-heart-rate line read at the top of zone 2 (IOS-189),
///   written as a pace. Apple's watts come from pace and body mass, so only this, the best paces and the per-kilogram
///   graphs follow fitness.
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
                    paceGraph("Best 10 km Pace", viewModel.bestTenKilometers,
                              footer: "Your fastest 10 km inside any run of the last six weeks. It needs no power or heart rate, so weight, a new watch and snow-covered ground bend it far less than the other graphs. It isn't a race: a fast finish counts.")
                    paceGraph("Best 5 km Pace", viewModel.bestFiveKilometers,
                              footer: "The same for 5 km.")
                    paceGraph("Pace at Easy Effort", viewModel.aerobicPace,
                              footer: "How fast you run on flat ground at the top of heart-rate zone 2. It gets faster as you get fitter, whatever your weight or watch. Cold weather, snow and tired legs slow it.")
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

    /// A graph of paces in seconds per kilometre, written as the athlete reads a pace ("5:48 /km") with faster higher up,
    /// in the pace colour of the activity screen (blue); power graphs are pink.
    @ViewBuilder
    private func paceGraph(_ title: String, _ points: [PowerProgressViewModel.Point], footer: String) -> some View {
        if !points.isEmpty, let measure = ActivityPaceMeasure(sport: .running, system: .deviceDefault) {
            let plotted = points.map {
                PowerProgressViewModel.Point(date: $0.date, value: measure.plotted(measure.value(secondsPerKilometer: $0.value)))
            }
            Section {
                if let last = points.last {
                    let text = measure.text(measure.value(secondsPerKilometer: last.value))
                    LabeledContent("Now", value: text)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Now")
                        .accessibilityValue(text)
                }
                Chart(plotted) { point in
                    LineMark(x: .value("Week", point.date), y: .value(title, point.value))
                        .foregroundStyle(Color.blue)
                        .interpolationMethod(.monotone)
                    PointMark(x: .value("Week", point.date), y: .value(title, point.value))
                        .foregroundStyle(Color.blue)
                        .symbolSize(points.count > 1 ? 20 : 60)
                }
                .chartYScale(domain: PowerProgressViewModel.domain(plotted))
                .chartYAxis {
                    AxisMarks { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let plottedValue = value.as(Double.self) { Text(measure.figureText(-plottedValue)) }
                        }
                    }
                }
                .frame(height: 140)
                .accessibilityElement()
                .accessibilityLabel(PowerProgressViewModel.paceSummary(title, points, measure: measure))
            } header: {
                Text(title)
            } footer: {
                Text(footer)
            }
        }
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
                .chartYScale(domain: PowerProgressViewModel.domain(points))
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
}
