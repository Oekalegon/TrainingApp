import SwiftUI
import TrainingCore

/// Where a course's cards lead (IOS-158): the full map or the elevation detail.
enum CourseCardDestination: Hashable, Identifiable {
    case map
    case elevation

    var id: Self { self }
}

/// A course's map and Elevation cards (IOS-158), as `Form` or `List` sections. The map card opens the full map; the
/// Elevation card opens its detail screen. A course this device doesn't have, or without heights, says so where the
/// cards would be. A course's own screen draws the map at the top instead, and has only the Elevation card from here
/// (APP-88).
///
/// The screens they open are pushed by ``SwiftUICore/View/courseCardDestinations(_:viewModel:system:)`` on the
/// screen's `Form`, not here: a `navigationDestination` inside a `Form` (a lazy container) can be ignored. On the Mac,
/// whose inspector pushes nothing, they open as sheets (IOS-159).
struct CourseCardsSection: View {
    let viewModel: CourseViewModel
    /// The screen to push, set by a tap on a card.
    @Binding var destination: CourseCardDestination?
    /// The section's header: the course's name in the Planned Workout view, none in the course's own screen.
    var showsName = true
    /// Whether the map, or the length without one, has a card of its own; not in the course's own screen, which has the
    /// map at the top and the length in its details (APP-88).
    var showsMap = true
    var system: DistanceSystem = .deviceDefault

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
                    if !showsMap {
                        EmptyView()
                    } else if let map = viewModel.map {
                        Section(header: header) {
                            CourseMapCard(map: map, distanceMeters: course.distanceMeters, system: system) {
                                destination = .map
                            }
                        }
                    } else {
                        // Without a map (no maps on this device) the length still shows.
                        Section(header: header) {
                            LabeledContent("Distance", value: ActivityDistanceTrack.axisText(meters: course.distanceMeters, in: system))
                        }
                    }
                    Section {
                        if let elevation = viewModel.elevation {
                            CourseElevationCard(elevation: elevation, system: system) { destination = .elevation }
                        } else if let text = viewModel.noElevationText {
                            Text(text).foregroundStyle(.secondary)
                        }
                    } header: {
                        Text("Elevation")
                    } footer: {
                        // A drawn course's heights are the elevation model's (IOS-163), whose licence asks for the credit.
                        if course.source == .drawn, viewModel.elevation != nil { Text(CourseHeightsCredit.text) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var header: some View {
        if showsName { Text("Course: \(viewModel.name)") }
    }
}

extension View {
    /// Pushes the screen a course card leads to (IOS-158), for ``CourseCardsSection``; put on the screen's `Form`. On
    /// the Mac it opens as a sheet with a Done button (IOS-159).
    func courseCardDestinations(
        _ destination: Binding<CourseCardDestination?>, viewModel: CourseViewModel?, system: DistanceSystem = .deviceDefault
    ) -> some View {
        #if os(macOS)
        sheet(item: destination) { target in
            CourseCardSheet(target: target, viewModel: viewModel, system: system)
        }
        #else
        navigationDestination(item: destination) { target in
            CourseCardScreen(target: target, viewModel: viewModel, system: system)
        }
        #endif
    }
}

/// The screen a course card leads to: the full map or the elevation detail.
private struct CourseCardScreen: View {
    let target: CourseCardDestination
    let viewModel: CourseViewModel?
    let system: DistanceSystem

    var body: some View {
        switch target {
        case .map:
            if let map = viewModel?.map { CourseMapScreen(map: map, name: viewModel?.name ?? "") }
        case .elevation:
            if let elevation = viewModel?.elevation {
                CourseElevationDetailScreen(elevation: elevation, routeMap: viewModel?.map, system: system)
            }
        }
    }
}

#if os(macOS)
/// A course card's screen as a sheet on the Mac (IOS-159), large enough to read, with Done.
private struct CourseCardSheet: View {
    let target: CourseCardDestination
    let viewModel: CourseViewModel?
    let system: DistanceSystem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            CourseCardScreen(target: target, viewModel: viewModel, system: system)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .frame(minWidth: 640, idealWidth: 900, minHeight: 480, idealHeight: 700)
    }
}
#endif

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
