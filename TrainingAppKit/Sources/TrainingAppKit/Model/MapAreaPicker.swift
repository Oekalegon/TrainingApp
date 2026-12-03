import Foundation
import GeoCore
import MapDownload
import Observation

/// What the Map tab does between a tap on a download button and the download sheet (MVP4-102): whether the athlete is framing an
/// area, and the naming of the area's place. Naming can take a few seconds, so it can be cancelled, and a cancelled one never opens
/// the sheet.
@Observable @MainActor
final class MapAreaPicker {
    /// Whether the athlete is framing an area to download.
    private(set) var isSelecting = false
    /// Whether a place is being named for a download, so a second tap doesn't start a second one.
    private(set) var isNaming = false
    private var naming: Task<Void, Never>?
    private let placeName: @MainActor (Coordinate) async -> String

    /// - Parameter placeName: Names the place near a position.
    init(placeName: @escaping @MainActor (Coordinate) async -> String = { await PlaceName.name(near: $0) }) {
        self.placeName = placeName
    }

    /// Starts framing an area. A download that is still being named is dropped.
    func startSelecting() {
        stopNaming()
        isSelecting = true
    }

    /// Leaves the framing, and drops a download that is still being named.
    func cancel() {
        stopNaming()
        isSelecting = false
    }

    /// Names the place at `coordinate` and hands over the area to download, leaving the framing. Does nothing while another place is
    /// being named.
    ///
    /// - Parameters:
    ///   - coordinate: The position the area is named after.
    ///   - area: Makes the area from the name, or `nil` where there can't be one.
    ///   - open: Shows the download of the area. Not called when the naming was cancelled.
    /// - Returns: The naming, or `nil` when one was already running.
    @discardableResult
    func prepare(
        near coordinate: Coordinate, area: @escaping @MainActor (String) -> MapArea?, open: @escaping @MainActor (MapArea) -> Void
    ) -> Task<Void, Never>? {
        guard !isNaming else { return nil }
        isNaming = true
        let task = Task {
            let name = await placeName(coordinate)
            // Cancelled: whoever cancelled has reset the state, and another naming may be running by now.
            guard !Task.isCancelled else { return }
            isNaming = false
            guard let area = area(name) else { return }
            isSelecting = false
            open(area)
        }
        naming = task
        return task
    }

    private func stopNaming() {
        naming?.cancel()
        naming = nil
        isNaming = false
    }
}
