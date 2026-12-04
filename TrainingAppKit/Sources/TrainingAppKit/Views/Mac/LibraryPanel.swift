#if os(macOS)
import SwiftUI

/// The panel left of the calendar: the workout library (MAC-104), or the races and goals (MAC-105).
struct LibraryPanel: View {
    enum Tab: String {
        case workouts, racesAndGoals
    }

    let viewModel: MonthCalendarViewModel
    @Binding var drag: CalendarDrag?
    @AppStorage("libraryPanelTab") private var tab = Tab.workouts

    var body: some View {
        VStack(spacing: 0) {
            Picker("Show", selection: $tab) {
                Text("Workouts").tag(Tab.workouts)
                Text("Races & Goals").tag(Tab.racesAndGoals)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding([.horizontal, .top], 8)
            switch tab {
            case .workouts: WorkoutLibraryPanel(viewModel: viewModel, drag: $drag)
            case .racesAndGoals: RacesGoalsPanel(viewModel: viewModel)
            }
        }
        // Here, whichever side is shown: the inspector reads the library too. Again after a reload of the
        // calendar, since how often a workout is planned may have changed.
        .task(id: viewModel.revision) { await viewModel.reloadLibrary() }
    }
}
#endif
