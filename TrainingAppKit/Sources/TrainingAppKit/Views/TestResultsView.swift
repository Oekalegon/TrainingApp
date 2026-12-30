import Charts
import SwiftUI
import TrainingCore

/// More ▸ Test Results (TRN-58): a row for each test and course with its latest result, which pushes its history.
struct TestResultsView<Destination: View>: View {
    @State private var viewModel: TestResultsViewModel
    /// A test's history screen. The caller's, as how a result opens its activity differs: a screen that pushes has to
    /// declare that on the history screen itself, or the push would take the history off the stack.
    let destination: (PerformanceTestSeries) -> Destination

    init(model: TrainingModel, @ViewBuilder destination: @escaping (PerformanceTestSeries) -> Destination) {
        _viewModel = State(initialValue: TestResultsViewModel(model: model))
        self.destination = destination
    }

    var body: some View {
        List {
            if let message = viewModel.errorMessage {
                Text(message).foregroundStyle(.red)
            }
            if let series = viewModel.series {
                ForEach(series) { series in
                    NavigationLink {
                        destination(series)
                    } label: {
                        row(series)
                    }
                }
            }
        }
        .overlay {
            if viewModel.series?.isEmpty == true {
                ContentUnavailableView(
                    "No Test Results Yet", systemImage: "stopwatch",
                    description: Text("Plan a performance test from the Workout Library and do it with your Watch."))
            } else if viewModel.series == nil, viewModel.errorMessage == nil {
                ProgressView()
            }
        }
        .navigationTitle("Test Results")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task { await viewModel.load() }
    }

    @ViewBuilder
    private func row(_ series: PerformanceTestSeries) -> some View {
        if let latest = series.entries.first {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(series.title).appFont(.subheadline).foregroundStyle(.secondary)
                    Text(latest.valueText).appFont(.title2).monospacedDigit()
                    Text(latest.changeText).appFont(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if series.entries.count > 1 {
                    TestResultChart(series: series, isCompact: true)
                        .frame(width: 90, height: 32)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}
