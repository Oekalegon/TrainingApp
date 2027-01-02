import SwiftUI
import TrainingCore

/// The Test Segment rows of a performance test's template or planned workout (TRN-67): the segment picker, cutting one
/// from the course, and a warning when the course doesn't contain it.
struct TestSegmentRow: View {
    var title = "Test Segment"
    let model: TrainingModel
    let selection: UUID?
    /// The course the test is run on, to cut from and to check against; `nil` for none.
    let courseID: UUID?
    /// The template's segment, offered to a planned workout that has none of its own.
    var inheritedID: UUID?
    /// Whether the selection is a plan's, which can follow its template or have none whatever that has.
    var canInherit = false
    let onChoose: @MainActor (UUID?) async -> Void
    @State private var cut: SegmentCutViewModel?
    @State private var warning: String?

    /// The segment the test is run on: the chosen one, or else the template's.
    private var effectiveID: UUID? {
        if selection == PlannedActivity.noCourseID { return nil }
        return selection ?? inheritedID
    }

    var body: some View {
        Group {
            Picker(title, selection: Binding(get: { selection }, set: { id in Task { await onChoose(id) } })) {
                if canInherit, let inheritedID {
                    Text("Template’s (\(name(of: inheritedID)))").tag(nil as UUID?)
                    Text("None").tag(PlannedActivity.noCourseID as UUID?)
                } else {
                    Text("None").tag(selection == PlannedActivity.noCourseID ? selection : nil)
                }
                ForEach(model.courses) { course in
                    Text(course.name).tag(course.id as UUID?)
                }
                if let selection, selection != PlannedActivity.noCourseID,
                   !model.courses.contains(where: { $0.id == selection }) {
                    Text("Segment not on this device").tag(selection as UUID?)
                }
            }
            // On the picker, not the Group: a modifier on a group in a form runs once for every row.
            .task(id: [effectiveID, courseID]) {
                warning = await TestSegmentText.warning(segmentID: effectiveID, courseID: courseID, model: model)
            }
            if let courseID, courseID != PlannedActivity.noCourseID, model.courses.contains(where: { $0.id == courseID }) {
                Button("Cut Segment from Course…", systemImage: "scissors") {
                    cut = SegmentCutViewModel(courseID: courseID, model: model) { await onChoose($0) }
                }
                .sheet(item: $cut) { SegmentCutView(viewModel: $0) }
            }
            if let warning {
                Label(warning, systemImage: "exclamationmark.triangle")
                    .appFont(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    private func name(of id: UUID) -> String {
        model.courses.first { $0.id == id }?.name ?? "not on this device"
    }
}
