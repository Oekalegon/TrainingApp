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
            if let planID, let plan = viewModel.plan(id: planID) {
                content(plan, viewModel: viewModel)
            } else {
                ContentUnavailableView(
                    "Workout Not Shown", systemImage: "calendar",
                    description: Text("Show its month in the calendar to see it here.")
                )
            }
        }
        .frame(minWidth: 380, minHeight: 420)
    }

    private func content(_ plan: PlannedActivity, viewModel: MonthCalendarViewModel) -> some View {
        let workout = viewModel.workout(ofPlan: plan.id)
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
