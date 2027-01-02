import SwiftUI
import TrainingCore

/// The sheet that cuts a test segment out of a course (TRN-67): the course's map and elevation with the segment marked,
/// and a slider for each end.
struct SegmentCutView: View {
    @Bindable var viewModel: SegmentCutViewModel
    var system: DistanceSystem = .deviceDefault
    @Environment(\.dismiss) private var dismiss
    @Environment(\.activityRouteSource) private var routeSource
    @State private var map: RouteMapViewModel?

    var body: some View {
        NavigationStack {
            Form {
                if viewModel.course != nil {
                    Section {
                        if let map, let course = viewModel.course {
                            RouteMapView(
                                viewModel: map, topInset: 0, bottomInset: 0, showsCredit: true, sketchesWithoutMap: true,
                                highlight: CourseRouteLine.coordinates(
                                    fromDistance: viewModel.start, to: viewModel.end,
                                    ofCourseLength: course.distanceMeters, on: map.route),
                                showsLabels: false)
                                .frame(height: 200)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        if let elevation = viewModel.elevation {
                            CourseElevationChart(
                                elevation: elevation, system: system,
                                span: viewModel.start...max(viewModel.end, viewModel.start))
                        }
                    }
                    Section {
                        slider("Start", value: viewModel.start) { viewModel.setStart($0) }
                        slider("End", value: viewModel.end) { viewModel.setEnd($0) }
                        LabeledContent("Segment Length", value: distance(viewModel.segmentMeters))
                        TextField("Name", text: $viewModel.name)
                    } footer: {
                        Text("The segment is saved as a course of its own.")
                    }
                } else if viewModel.error == nil {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Cut Segment")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use Segment") { Task { if await viewModel.save() { dismiss() } } }
                        .disabled(!viewModel.canSave)
                }
            }
            .alert(
                "Couldn't Cut the Segment",
                isPresented: Binding(get: { viewModel.error != nil }, set: { if !$0 { viewModel.error = nil } }),
                presenting: viewModel.error
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { Text($0) }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
        .task {
            await viewModel.load()
            if let course = viewModel.course { map = ActivityRouteSource.courseMapMaker(routeSource)?(course) }
        }
    }

    private func distance(_ meters: Double) -> String {
        ActivityDistanceTrack.axisText(meters: meters, in: system)
    }

    private func slider(_ label: String, value: Double, set: @escaping (Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(label, value: distance(value))
            Slider(value: Binding(get: { value }, set: set), in: 0...max(viewModel.length, 1)) { Text(label) }
                .labelsHidden()
                .accessibilityValue(distance(value))
        }
    }
}
