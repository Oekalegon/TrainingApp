import FeatureStore
import Foundation
import GeoCore
import MapLibrary
import MapRender
import MapStyle
import MapUI
import SwiftUI
import TrainingCore

/// Drawing a course on the map, or changing one (IOS-162), on the iPhone and the Mac: a tap or click adds a point at the
/// end, joined to the last along the paths (or straight, with Follow Paths off); a tap on a point selects it, and the next
/// tap elsewhere moves it there. Undo, redo and Delete Point are under the map with the length and the climb. Save asks
/// for a name. The Mac's main content shows the map alone, with the rest in its panel (``CourseDraft``, APP-84).
///
/// The line is drawn as a live overlay (GeoMapKit's `mapLiveOverlays`), so it follows every change and every pan at once,
/// without the map drawing a new picture.
struct CourseDrawingView: View {
    let library: MapLibrary
    let courses: CoursesViewModel
    /// `false` where the map is all this view shows, as in the Mac's main content: the panel beside it has the figures
    /// and the buttons, and the course saves itself (APP-84).
    private var showsControls = true
    /// Called with the saved course, or `nil` when the drawing was cancelled.
    let onDone: (Course?) -> Void
    @State private var drawing: CourseDrawing
    /// Where to look first: where the Map tab was looking, for a new course; `nil` fits the course or the maps.
    private let start: (center: Coordinate, zoom: Double)?
    @State private var maps: OpenedMaps?
    @State private var center = Coordinate(latitude: 20, longitude: 0)
    @State private var zoom = 2.0
    @State private var bearing = 0.0
    @State private var size = CGSize(width: 400, height: 600)
    @State private var hasLooked = false
    @State private var isNaming = false
    @State private var name = ""
    @State private var isConfirmingDiscard = false
    @State private var isSaving = false
    /// Why the last save failed. Its own, not the courses' ``CoursesViewModel/errorMessage``: the screen under the
    /// drawing has an alert on that one too, and two alerts can't show at once.
    @State private var saveError: String?
    @State private var isNight = MapType.isNight(at: .now)
    private let system = DistanceSystem.deviceDefault

    /// A new course, looking at `center` and `zoom` (the Map tab's view), or fitting the maps when `nil`.
    init(
        library: MapLibrary, courses: CoursesViewModel, start: (center: Coordinate, zoom: Double)? = nil,
        onDone: @escaping (Course?) -> Void
    ) {
        self.library = library
        self.courses = courses
        self.start = start
        self.onDone = onDone
        _drawing = State(initialValue: CourseDrawing(pathFinder: nil))
    }

    /// The map alone for `drawing`, which is held outside (``CourseDraft``).
    init(
        library: MapLibrary, courses: CoursesViewModel, mapFor drawing: CourseDrawing,
        start: (center: Coordinate, zoom: Double)? = nil
    ) {
        self.library = library
        self.courses = courses
        self.showsControls = false
        self.start = start
        self.onDone = { _ in }
        _drawing = State(initialValue: drawing)
    }

    /// Changing `course`.
    init(
        library: MapLibrary, courses: CoursesViewModel, editing course: Course,
        onDone: @escaping (Course?) -> Void
    ) {
        self.library = library
        self.courses = courses
        self.start = nil
        self.onDone = onDone
        _drawing = State(initialValue: CourseDrawing.editing(course, pathFinder: nil))
        _name = State(initialValue: course.name)
    }

    var body: some View {
        Group {
            if showsControls {
                sheet
            } else {
                mapLayer
                    // The Map view opens where the course was drawn.
                    .onDisappear { if hasLooked { MapCamera(center: center, zoom: zoom).store() } }
            }
        }
        .confirmationDialog("Discard this course?", isPresented: $isConfirmingDiscard, titleVisibility: .visible) {
            Button("Discard Changes", role: .destructive) { onDone(nil) }
            Button("Keep Drawing", role: .cancel) {}
        }
        .alert("Name the Course", isPresented: $isNaming) {
            TextField("Name", text: $name)
            Button("Save") { save() }
                .disabled(!CoursesViewModel.isValidName(name))
            Button("Cancel", role: .cancel) {}
        }
        .alert("Couldn't Save", isPresented: Binding(
            get: { saveError != nil }, set: { if !$0 { saveError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(saveError ?? "")
        }
        .task { open() }
    }

    private var sheet: some View {
        NavigationStack {
            VStack(spacing: 0) {
                mapLayer
                CourseDrawingBar(drawing: drawing, system: system)
            }
            .navigationTitle(drawing.original == nil ? "New Course" : "Edit Course")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { cancelButton }
                ToolbarItem(placement: .confirmationAction) { saveButton }
            }
        }
        #if os(macOS)
        .frame(minWidth: 720, minHeight: 560)
        #endif
    }

    private var cancelButton: some View {
        Button("Cancel") {
            if drawing.hasChanges { isConfirmingDiscard = true } else { onDone(nil) }
        }
    }

    private var saveButton: some View {
        Button("Save") { isNaming = true }
            .disabled(!drawing.canSave || isSaving || (drawing.original != nil && !drawing.hasChanges && name == drawing.original?.name))
    }

    @ViewBuilder
    private var mapLayer: some View {
        GeometryReader { proxy in
            Color.clear.onChange(of: proxy.size, initial: true) { _, new in size = new }
            if let source = WorldOverview.display(over: maps?.source) {
                MapView(source: source, style: MapType.automatic.style(isNight: isNight), center: $center, zoom: $zoom, bearing: $bearing)
                    .id((maps?.key ?? "") + MapType.automatic.resolved(isNight: isNight).rawValue)
                    .onMapTap { coordinate in drawing.tap(coordinate, in: viewport) }
                    .mapLiveOverlays([CourseDrawingOverlay(drawing: drawing)])
                    .appMapTerrain()
                    .accessibilityLabel("Map")
                    .accessibilityHint("Tap to add a point to the course. Tap a point to move it with the next tap.")
            } else {
                ContentUnavailableView {
                    Label("No Map", systemImage: "map")
                } description: {
                    Text("Maps of where you train come from your Mac.")
                }
            }
        }
    }

    /// The viewport the map shows now, for finding the point under a tap.
    private var viewport: MapViewport {
        MapViewport(center: center, zoom: zoom, width: size.width, height: size.height, bearing: bearing)
    }

    /// Opens the maps, gives the drawing the paths of the athlete's maps, and looks at the course, the start or the maps.
    private func open() {
        let all = library.openAll()
        maps = all
        if let source = all.source { drawing.pathFinder = CoursePathFinder(source: source).finder }
        // The climb while drawing, where the blocks' heights are here (IOS-163).
        drawing.heights = { await HeightLookup.app.height(at: $0) }
        guard !hasLooked else { return }
        hasLooked = true
        if let start {
            center = start.center
            zoom = start.zoom
        } else if let view = CourseDrawingPlan.view(of: drawing.anchors.map(\.coordinate), mapBounds: all.bounds, viewSize: size) {
            center = view.center
            zoom = view.zoom
        }
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        let chosen = name
        Task {
            await drawing.settled()
            let saved = await courses.saveDrawing(drawing, named: chosen)
            isSaving = false
            if let saved {
                onDone(saved)
            } else {
                saveError = courses.errorMessage
                courses.errorMessage = nil
            }
        }
    }
}

/// The bar under the map: the length and the climb, Follow Paths, Delete Point, Undo and Redo, and what a tap does now.
private struct CourseDrawingBar: View {
    let drawing: CourseDrawing
    let system: DistanceSystem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                figure("Distance", CourseDrawingPlan.distanceText(drawing.distance, in: system))
                figure("Climb", drawing.climb.map { ActivityDetailViewModel.heightText($0, in: system) } ?? "–")
                Spacer(minLength: 0)
                if drawing.isRouting { ProgressView().controlSize(.small) }
            }
            HStack(spacing: 12) {
                Toggle("Follow Paths", isOn: Binding(get: { drawing.followsPaths }, set: { drawing.followsPaths = $0 }))
                    .fixedSize()
                Spacer(minLength: 0)
                Button("Delete Point", systemImage: "trash") { drawing.deleteSelected() }
                    .disabled(drawing.selected == nil || drawing.isRouting)
                    .keyboardShortcut(.delete, modifiers: [])
                Button("Undo", systemImage: "arrow.uturn.backward") { drawing.undo() }
                    .disabled(!drawing.canUndo || drawing.isRouting)
                    .keyboardShortcut("z", modifiers: .command)
                Button("Redo", systemImage: "arrow.uturn.forward") { drawing.redo() }
                    .disabled(!drawing.canRedo || drawing.isRouting)
                    .keyboardShortcut("z", modifiers: [.command, .shift])
            }
            .labelStyle(.iconOnly)
            Text(CourseDrawingPlan.hint(anchorCount: drawing.anchors.count, selected: drawing.selected))
                .appFont(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(.bar)
    }

    private func figure(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).appFont(.caption).foregroundStyle(.secondary)
            Text(value).appFont(.headline).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// The line being drawn and its points, as a live overlay: the selected point larger and orange.
struct CourseDrawingOverlay: MapOverlay {
    /// One id: the live layer draws whatever the drawing holds at every frame.
    static let id = UUID()
    let overlayID = CourseDrawingOverlay.id
    let points: [Coordinate]
    let anchors: [Coordinate]
    let selected: Int?

    @MainActor
    init(drawing: CourseDrawing) {
        points = drawing.points.map(CourseDrawing.coordinate)
        anchors = drawing.anchors.map(\.coordinate)
        selected = drawing.selected
    }

    func items(for viewport: MapViewport) -> [OverlayItem] {
        var items: [OverlayItem] = []
        if points.count >= 2 {
            let style = OverlayLineStyle(
                color: MapColor(hex: 0xE5_3935), width: 4, casing: .init(color: MapColor(hex: 0xFFFFFF), extraPoints: 2))
            items.append(.line(OverlayLine(points: points.map(viewport.screenPoint(for:)), style: style)))
        }
        for (index, anchor) in anchors.enumerated() {
            let isSelected = index == selected
            items.append(.marker(OverlayMarker(
                center: viewport.screenPoint(for: anchor), radius: isSelected ? 9 : 6,
                fill: isSelected ? MapColor(hex: 0xFB_8C00) : MapColor(hex: 0xE5_3935),
                outline: MapColor(hex: 0xFFFFFF), outlineWidth: 2)))
        }
        return items
    }
}

extension View {
    /// Presents the course drawing (IOS-162): across the whole screen on the iPhone, where the map needs the room, and as
    /// a sheet on the Mac.
    ///
    /// - Parameter onDismiss: Runs once the drawing is gone: what follows a save (a note, opening the course) goes here,
    ///   since SwiftUI can drop an alert or a push asked for while the drawing is still closing.
    func courseDrawing<Content: View>(
        isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        #if os(iOS)
        fullScreenCover(isPresented: isPresented, onDismiss: onDismiss, content: content)
        #else
        sheet(isPresented: isPresented, onDismiss: onDismiss, content: content)
        #endif
    }
}
