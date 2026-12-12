import SwiftUI
import TrainingCore

/// A course's map and Elevation cards (IOS-158), as `Form` sections: in a course's own screen and in the Planned
/// Workout view. The map card opens the full map; the Elevation card opens its detail screen. A course this device
/// doesn't have, or without heights, says so where the cards would be.
struct CourseCardsSection: View {
    let viewModel: CourseViewModel
    /// The section's header: the course's name in the Planned Workout view, none in the course's own screen.
    var showsName = true
    var system: DistanceSystem = .deviceDefault
    @State private var isShowingMap = false
    @State private var isShowingElevation = false

    var body: some View {
        Group {
            switch viewModel.state {
            case .loading:
                Section(header: header) { ProgressView().frame(maxWidth: .infinity) }
            case .missing:
                Section(header: header) {
                    Text("This course isn’t on this device.")
                        .foregroundStyle(.secondary)
                }
            case .failed(let text):
                Section(header: header) { Text(text).foregroundStyle(.secondary) }
            case .loaded:
                if let course = viewModel.course {
                    if let map = viewModel.map {
                        Section(header: header) {
                            CourseMapCard(map: map, distanceMeters: course.distanceMeters, system: system) {
                                isShowingMap = true
                            }
                        }
                    } else if showsName {
                        Section(header: header) {
                            LabeledContent("Distance", value: ActivityDistanceTrack.axisText(meters: course.distanceMeters, in: system))
                        }
                    }
                    Section("Elevation") {
                        if let elevation = viewModel.elevation {
                            CourseElevationCard(elevation: elevation, system: system) { isShowingElevation = true }
                        } else if let text = viewModel.noElevationText {
                            Text(text).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationDestination(isPresented: $isShowingMap) {
            if let map = viewModel.map { CourseMapScreen(map: map, name: viewModel.name) }
        }
        .navigationDestination(isPresented: $isShowingElevation) {
            if let elevation = viewModel.elevation {
                CourseElevationDetailScreen(elevation: elevation, routeMap: viewModel.map, system: system)
            }
        }
    }

    @ViewBuilder
    private var header: some View {
        if showsName { Text("Course: \(viewModel.name)") }
    }
}

/// A course on the full map (IOS-158), to pan and zoom, with the names of places.
struct CourseMapScreen: View {
    /// A map of its own, so its size and position don't move the card's.
    @State private var map: RouteMapViewModel
    let name: String

    init(map: RouteMapViewModel, name: String) {
        _map = State(initialValue: RouteMapViewModel(route: map.route, library: map.library, supply: map.supply))
        self.name = name
    }

    var body: some View {
        RouteMapView(viewModel: map)
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle(name)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
    }
}
