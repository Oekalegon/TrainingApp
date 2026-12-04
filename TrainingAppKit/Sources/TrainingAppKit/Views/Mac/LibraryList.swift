#if os(macOS)
import SwiftUI

/// The library's workouts under their sports, with rows of the caller's making: the panel beside the
/// calendar and the choice of a workout for a day (MAC-104).
///
/// Not a `List`: on the Mac its table takes the mouse for itself, and a row with a click action can't be
/// dragged out of it. A plain stack drags like the workouts in the calendar do.
struct LibraryList<Row: View>: View {
    let sections: [WorkoutLibraryViewModel.SportSection]
    @ViewBuilder let row: (WorkoutLibraryViewModel.Entry) -> Row

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(sections) { section in
                    Text(section.sport.displayName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.top, 8)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(section.entries) { entry in
                        row(entry)
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 8)
        }
        .frame(maxHeight: .infinity)
    }
}
#endif
