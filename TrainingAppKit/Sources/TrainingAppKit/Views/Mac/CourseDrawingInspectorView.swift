#if os(macOS)
import SwiftUI
import TrainingCore

/// The inspector on a course being drawn or changed (APP-84): its name and length as ``CourseInspectorView`` has them,
/// the buttons that change its line, its elevation profile, climbs and grade zones, worked out again at every change,
/// and Delete. The course saves itself (``CourseDraft``).
struct CourseDrawingInspectorView: View {
    @Bindable var draft: CourseDraft
    /// Called by Delete.
    let onDelete: () -> Void
    @FocusState private var isNameFocused: Bool
    /// The elevation of the line as it stands; `nil` while it has under two points or a point without a height.
    @State private var elevation: CourseElevation?

    private var drawing: CourseDrawing { draft.drawing }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Label(draft.savedName, systemImage: MoreRoute.courses.systemImage).appFont(.headline)
                TextField("Name", text: $draft.name)
                    .focused($isNameFocused)
                    .onSubmit { draft.rename() }
                LabeledContent(
                    "Distance", value: CourseDrawingPlan.distanceText(drawing.distance, in: .deviceDefault))
                tools
            }
            .padding()
            Divider()
            if let elevation {
                CourseElevationDetailScreen(elevation: elevation, routeMap: nil)
                    .environment(\.isInWorkoutInfoPanel, true)
                // A drawn course's heights are the elevation model's, whose licence asks for the credit.
                if (drawing.original?.source ?? .drawn) == .drawn {
                    Text(CourseHeightsCredit.text).appFont(.caption2).foregroundStyle(.secondary).padding(.horizontal)
                }
            } else {
                Text(CourseDrawingPlan.noElevationText(pointCount: drawing.anchors.count))
                    .foregroundStyle(.secondary)
                    .padding()
                Spacer(minLength: 0)
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Button("Delete Course…", role: .destructive) { onDelete() }
                Text("A deleted course comes off the planned workouts, races and workout templates that have it.")
                    .appFont(.caption).foregroundStyle(.secondary)
            }
            .padding()
        }
        .onChange(of: isNameFocused) { if !isNameFocused { draft.rename() } }
        // A name still being typed when the window or the inspector goes.
        .onDisappear { draft.rename() }
        // A click on the map takes the keyboard from the name, for Delete and Undo.
        .onChange(of: drawing.anchors) { isNameFocused = false }
        .onChange(of: drawing.selected) { isNameFocused = false }
        .task(id: drawing.points) {
            // Off the main actor: it goes over every point. A newer line cancels this one's result.
            let course = drawing.course(named: "", now: .now)
            let made = await Task.detached { course.flatMap(CourseElevation.make) }.value
            if !Task.isCancelled { elevation = made }
        }
    }

    /// Follow Paths, Delete Point, Undo and Redo, and what a click does now.
    private var tools: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Toggle("Follow Paths", isOn: Binding(get: { drawing.followsPaths }, set: { drawing.followsPaths = $0 }))
                    .fixedSize()
                if drawing.isRouting { ProgressView().controlSize(.mini) }
                Spacer(minLength: 0)
                Group {
                    Button("Delete Point", systemImage: "trash") { drawing.deleteSelected() }
                        .disabled(drawing.selected == nil || drawing.isRouting || isNameFocused)
                        .keyboardShortcut(.delete, modifiers: [])
                        .help("Delete Point (⌫)")
                    Button("Undo", systemImage: "arrow.uturn.backward") { drawing.undo() }
                        .disabled(!drawing.canUndo || drawing.isRouting || isNameFocused)
                        .keyboardShortcut("z", modifiers: .command)
                        .help("Undo (⌘Z)")
                    Button("Redo", systemImage: "arrow.uturn.forward") { drawing.redo() }
                        .disabled(!drawing.canRedo || drawing.isRouting || isNameFocused)
                        .keyboardShortcut("z", modifiers: [.command, .shift])
                        .help("Redo (⇧⌘Z)")
                }
                .labelStyle(.iconOnly)
            }
            Text(CourseDrawingPlan.hint(anchorCount: drawing.anchors.count, selected: drawing.selected))
                .appFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .controlSize(.small)
    }
}
#endif
