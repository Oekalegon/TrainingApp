import SwiftUI
import TrainingCore

/// "New Course from Activity…" (IOS-164): the activities of the last year with a route on this device, newest first.
/// Picking one makes a course of its track and closes the list; the course is then `onSaved`'s.
struct ActivityRoutePicker: View {
    let courses: CoursesViewModel
    /// Called with the course made, after the list closed.
    var onSaved: (Course) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @State private var choices: [CoursesViewModel.RouteChoice]?

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("New Course from Activity")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        #endif
        .task { choices = await courses.routeChoices() }
    }

    @ViewBuilder private var content: some View {
        if let choices {
            if choices.isEmpty {
                ContentUnavailableView(
                    "No Activities with a Route", systemImage: "map",
                    description: Text("Activities of the last year that have a route on this device are listed here.")
                )
            } else {
                List(choices) { choice in
                    Button { save(choice) } label: { row(choice) }
                        .buttonStyle(.plain)
                        .disabled(courses.isImporting)
                }
            }
        } else {
            ProgressView()
        }
    }

    private func row(_ choice: CoursesViewModel.RouteChoice) -> some View {
        HStack(spacing: 12) {
            Image(systemName: choice.activity.sport.symbolName(venue: choice.activity.venue))
                .foregroundStyle(.secondary)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(choice.title)
                Text(choice.activity.start, format: .dateTime.weekday(.abbreviated).day().month().year())
                    .appFont(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let meters = choice.activity.distanceMeters {
                Text(ActivityDistanceTrack.axisText(meters: meters, in: .deviceDefault))
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
    }

    private func save(_ choice: CoursesViewModel.RouteChoice) {
        Task {
            guard let course = await courses.saveCourse(from: choice.activity, named: choice.title) else { return }
            dismiss()
            onSaved(course)
        }
    }
}

/// The note that a course was made of an activity, and where it went (IOS-164); and why one couldn't be, where no other
/// alert of the screen says it.
struct CourseFromActivityAlerts: ViewModifier {
    let courses: CoursesViewModel?
    /// Whether this modifier says why a course couldn't be made, on a screen without an alert for the courses' errors.
    var showsErrors = true
    /// Where the course went, after its name: " is in More ▸ Courses." on the iPhone.
    var whereItWent = " is in More ▸ Courses."

    func body(content: Content) -> some View {
        if let courses {
            content
                .alert(
                    "Saved as Course",
                    isPresented: Binding(get: { courses.savedCourse != nil }, set: { if !$0 { courses.savedCourse = nil } }),
                    presenting: courses.savedCourse
                ) { _ in
                    Button("OK", role: .cancel) {}
                } message: { course in
                    Text("“\(course.name)”\(whereItWent) Pick it as the course of a planned workout or race to run it again.")
                }
                .alert(
                    "Course",
                    isPresented: Binding(
                        get: { showsErrors && courses.errorMessage != nil }, set: { if !$0 { courses.errorMessage = nil } }),
                    presenting: courses.errorMessage
                ) { _ in
                    Button("OK", role: .cancel) {}
                } message: { Text($0) }
        } else {
            content
        }
    }
}
