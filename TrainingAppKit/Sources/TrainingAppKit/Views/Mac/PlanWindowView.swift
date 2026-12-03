#if os(macOS)
import SwiftUI
import TrainingCore

/// A planned workout in a window of its own (MAC-101): its day, how it stands and its steps. Editing
/// comes with the workout builder (MAC-104).
public struct PlanWindowView: View {
    private let session: PlanningSession
    private let planID: UUID?

    public init(session: PlanningSession, planID: UUID?) {
        self.session = session
        self.planID = planID
    }

    public var body: some View {
        PlanningSessionContent(session: session) { viewModel in
            PlanDetailsLoader(viewModel: viewModel, planID: planID)
                .id(ObjectIdentifier(viewModel))
        }
        .frame(minWidth: 380, minHeight: 420)
    }
}

/// Reads the plan from the stores, and again when the calendar's plans change, so the window doesn't
/// depend on the month shown.
private struct PlanDetailsLoader: View {
    let viewModel: MonthCalendarViewModel
    let planID: UUID?
    @State private var details: MonthCalendarViewModel.PlanDetails?
    @State private var hasRead = false
    @State private var imports = 0

    var body: some View {
        Group {
            if let details {
                content(details)
            } else if hasRead {
                ContentUnavailableView(
                    "Workout Not Found", systemImage: "calendar",
                    description: Text("This planned workout is no longer there.")
                )
            } else {
                ProgressView()
            }
        }
        .task(id: ReadKey(shown: planID.flatMap(viewModel.plan(id:)), imports: imports)) {
            if let planID { details = await viewModel.details(ofPlan: planID) }
            hasRead = true
        }
        .onCloudImport { imports += 1 }
    }

    /// What makes the plan worth reading again.
    private struct ReadKey: Equatable {
        let shown: PlannedActivity?
        let imports: Int
    }

    private func content(_ details: MonthCalendarViewModel.PlanDetails) -> some View {
        let plan = details.plan
        let workout = details.workout
        let calendar = viewModel.calendar
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(plan.date, format: Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
                    .weekday(.wide).day().month(.wide).year())
                    .foregroundStyle(.secondary)
                if plan.completedActivityID != nil {
                    Label("Done", systemImage: "checkmark.circle")
                }
                if let workout {
                    WorkoutStepCardList(blocks: WorkoutBlockCard.cards(for: workout.blocks))
                } else {
                    Text("This plan's workout is no longer in the library.")
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(workout?.name ?? "Workout")
    }
}
#endif
