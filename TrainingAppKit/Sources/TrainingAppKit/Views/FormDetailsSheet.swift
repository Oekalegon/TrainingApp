import SwiftUI
import TrainingCore

/// What a tap on the form graph opens (IOS-108): time in zone and the values per day of the micro-cycle the card shows,
/// under a segmented control. The two screens are the ones the week screen showed before its redesign (IOS-107);
/// they are not pushed but shown in this sheet, with its own navigation stack for their titles.
///
/// "Values" is ``MetricDetailView`` with a menu to pick load, fitness, fatigue or form. Its chart still pans and
/// zooms over other periods, but starts on the micro-cycle of the card.
struct FormDetailsSheet: View {
    let viewModel: MicroCycleViewModel
    let route: FormDetailsRoute

    /// The two screens of the sheet.
    enum Page: String, CaseIterable, Identifiable {
        case timeInZone = "Time in Zone"
        case values = "Values"

        var id: Self { self }
    }

    @State private var page = Page.timeInZone
    @State private var kind = TrainingMetricKind.load
    /// Kept while the sheet is open, so that picking another metric keeps the period chosen.
    @State private var chartPeriod = ChartPeriod.week
    @State private var histogram: HeartRateHistogram?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                switch page {
                case .timeInZone: timeInZone
                case .values: values
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { picker }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var picker: some View {
        VStack(spacing: 8) {
            Picker("Details", selection: $page) {
                ForEach(Page.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            if page == .values {
                Picker("Metric", selection: $kind) {
                    ForEach(TrainingMetricKind.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    @ViewBuilder
    private var timeInZone: some View {
        if let histogram {
            HeartRateZoneDetailView(
                histogram: histogram,
                periodDateRangeText: viewModel.periodDateRangeDescription(for: route.periodStart)
            )
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .task(id: route) { histogram = await viewModel.heartRateHistogram(for: route.periodStart) }
        }
    }

    private var values: some View {
        let start = route.periodStart
        return MetricDetailView(
            kind: kind,
            chartContext: MetricChartContext(
                metrics: viewModel.chartMetrics(for: start),
                dailyLoadSplit: viewModel.dailyLoadSplit(for: start),
                races: viewModel.chartRaces(for: start),
                subject: .period(viewModel.displayedPeriodRange(for: start)),
                calendar: viewModel.athleteCalendar
            ),
            period: $chartPeriod,
            bufferProvider: { range in await viewModel.chartBuffer(in: range) }
        )
        // A new metric starts a new screen: its chart, buffer and pan state are seeded in `init`.
        .id(kind)
    }
}

/// The micro-cycle whose details the form card opens (IOS-108); `Identifiable` for `.sheet(item:)`.
struct FormDetailsRoute: Identifiable, Hashable {
    /// The first day of the micro-cycle.
    let periodStart: Date

    var id: Date { periodStart }
}
