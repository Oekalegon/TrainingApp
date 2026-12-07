import Foundation
import GeoCore
import Observation
import TrainingCore

/// Keeps the Mac's map blocks up with the athlete's routes (MVP4-106): works out which blocks the routes received
/// from the iPhone pass through, and builds the ones that are missing, by itself, while the app is open (decided
/// 2026-12-07). The iPhone then fetches them over the direct link.
@Observable
@MainActor
final class MacMapsModel {
    /// What the model is doing, for the calendar's status bar.
    enum Status: Equatable {
        case idle
        /// Building `count` blocks.
        case building(count: Int, progress: MapBuildProgress)
        case failed(String)
    }

    private(set) var status = Status.idle
    /// The blocks that are built.
    private(set) var builtCount = 0
    private let routes: any RouteStore
    private let builder: any MapBlockBuilding
    private var isUpdating = false
    /// Routes arrived while a build ran: look again after it.
    private var isUpdateRequested = false

    init(routes: any RouteStore, builder: any MapBlockBuilding) {
        self.routes = routes
        self.builder = builder
    }

    /// The blocks the stored routes need that are not built yet.
    func missingTiles() async throws -> Set<TileID> {
        var needed = Set<TileID>()
        for id in try await routes.activityIDsWithRoute() {
            if let route = try await routes.route(activityID: id) {
                needed.formUnion(MapBlockNeeds.tiles(for: [route]))
            }
        }
        let built = try await builder.builtTiles()
        builtCount = built.count
        return needed.subtracting(built)
    }

    /// Builds the missing blocks. Called when the app opens and when routes came in; a call while a build runs is
    /// remembered and runs after it.
    func update() async {
        guard !isUpdating else {
            isUpdateRequested = true
            return
        }
        isUpdating = true
        defer { isUpdating = false }
        repeat {
            isUpdateRequested = false
            do {
                let missing = try await missingTiles()
                guard !missing.isEmpty else {
                    status = .idle
                    continue
                }
                status = .building(count: missing.count, progress: MapBuildProgress(phase: .downloading, fraction: nil))
                try await builder.build(missing) { [weak self] progress in
                    Task { @MainActor in self?.show(progress, count: missing.count) }
                }
                builtCount = try await builder.builtTiles().count
                status = .idle
            } catch is CancellationError {
                status = .idle
                return
            } catch {
                status = .failed("The maps couldn't be built: \(error.localizedDescription)")
            }
        } while isUpdateRequested
    }

    private func show(_ progress: MapBuildProgress, count: Int) {
        guard case .building = status else { return }
        status = .building(count: count, progress: progress)
    }
}
