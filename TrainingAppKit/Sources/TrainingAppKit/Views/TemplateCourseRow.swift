import SwiftUI
import TrainingCore

/// The Default Course row of a workout template (TRN-56): the course its planned workouts are run on unless one says
/// otherwise. Built-in templates have it too.
struct TemplateCourseRow: View {
    @Bindable var viewModel: WorkoutLibraryViewModel
    let templateID: UUID
    /// The add button as a small icon after the picker (the Mac's inspector).
    var isCompact = false

    var body: some View {
        Group {
            CoursePickerRow(
                title: "Default Course",
                selection: Binding(
                    get: { viewModel.defaultCourseID(ofTemplate: templateID) },
                    set: { id in Task { await viewModel.setDefaultCourse(id, forTemplate: templateID) } }),
                courses: viewModel.courses, importError: $viewModel.defaultCourseError,
                errorTitle: "Couldn't Set Course", isImporting: viewModel.isImportingCourse,
                onImport: { url in Task { await viewModel.importDefaultCourse(from: url, forTemplate: templateID) } },
                isCompact: isCompact)
            if viewModel.showsTestSegment(ofTemplate: templateID) {
                TestSegmentRow(
                    title: "Default Test Segment", model: viewModel.trainingModel,
                    selection: viewModel.defaultTestSegmentID(ofTemplate: templateID),
                    courseID: viewModel.defaultCourseID(ofTemplate: templateID)
                ) { id in await viewModel.setDefaultTestSegment(id, forTemplate: templateID) }
            }
        }
    }
}
