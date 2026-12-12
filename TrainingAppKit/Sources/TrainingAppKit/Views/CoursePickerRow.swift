import SwiftUI
import TrainingCore

/// The Course row of a planned workout's or race's form (IOS-158): none, one of the athlete's courses, or a new one
/// from a GPX file, which is added to the Courses list and chosen.
struct CoursePickerRow: View {
    @Binding var selection: UUID?
    let courses: [CourseSummary]
    /// Why the last GPX file couldn't be added, shown in an alert and cleared when it closes.
    @Binding var importError: String?
    /// Whether a GPX file is being read, which disables the row.
    var isImporting = false
    /// Reads the picked file, adds its course and chooses it.
    let onImport: (URL) -> Void
    /// Called once a choice is made, for a form that saves as it goes (the Mac's inspector).
    var onCommit: (() -> Void)?
    @State private var isPicking = false

    var body: some View {
        Picker("Course", selection: Binding(get: { selection }, set: {
            selection = $0
            onCommit?()
        })) {
            Text("None").tag(nil as UUID?)
            ForEach(courses) { course in
                Text(course.name).tag(course.id as UUID?)
            }
            // A course that isn't in the list (not on this device yet) keeps its row rather than reading as none.
            if let selection, !courses.contains(where: { $0.id == selection }) {
                Text("Course not on this device").tag(selection as UUID?)
            }
        }
        .disabled(isImporting)
        Button("Add Course from GPX File…", systemImage: "square.and.arrow.down") { isPicking = true }
            .disabled(isImporting)
            .fileImporter(isPresented: $isPicking, allowedContentTypes: CoursesView.gpxTypes) { result in
                switch result {
                case .success(let url): onImport(url)
                case .failure(let error): importError = error.localizedDescription
                }
            }
            .alert(
                "Couldn't Add Course", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } }),
                presenting: importError
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { Text($0) }
    }
}
