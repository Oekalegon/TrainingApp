import Foundation
import Testing
import TrainingCore

@testable import TrainingAppKit

@MainActor
@Suite("MicroCycleViewModel.metricChartContext (IOS-108)")
struct MicroCycleViewModelMetricChartTests {
    private func makeViewModel() -> MicroCycleViewModel {
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let store = InMemoryStore()
        let model = TrainingModel(
            stores: StoreSet(
                activityStore: store, planStore: store, workoutStore: store,
                cycleStore: store, raceStore: store, athleteStore: store
            ),
            athlete: athlete
        )
        return MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test("The subject is the whole micro-cycle asked for, not the displayed one")
    func subjectIsTheAskedPeriod() {
        let viewModel = makeViewModel()
        let calendar = viewModel.athleteCalendar
        let other = calendar.date(byAdding: .day, value: 7, to: viewModel.displayedPeriodStart)!

        let context = viewModel.metricChartContext(for: other)

        #expect(context.subject == .period(viewModel.displayedPeriodRange(for: other)))
        #expect(context.subject != .period(viewModel.displayedPeriodRange(for: viewModel.displayedPeriodStart)))
        #expect(context.calendar == calendar)
    }

    @Test("The seed metrics are the window of that micro-cycle")
    func metricsAreThatPeriodsWindow() {
        let viewModel = makeViewModel()
        let start = viewModel.displayedPeriodStart

        let context = viewModel.metricChartContext(for: start)

        #expect(context.metrics == viewModel.chartMetrics(for: start))
        #expect(context.races == viewModel.chartRaces(for: start))
    }
}
