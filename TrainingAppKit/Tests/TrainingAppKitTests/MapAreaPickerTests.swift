import GeoCore
import MapDownload
import Testing

@testable import TrainingAppKit

@MainActor
@Suite("Picking an area to download (MVP4-102)")
struct MapAreaPickerTests {
    private let centre = Coordinate(latitude: 47.14, longitude: 9.52)

    private func picker() -> MapAreaPicker { MapAreaPicker(placeName: { _ in "Vaduz" }) }

    private func area(_ name: String) -> MapArea? { MapArea.around(centre, name: name) }

    @Test("a named area is handed over, and the framing ends")
    func opens() async {
        let picker = picker()
        picker.startSelecting()
        var opened: [String] = []
        let task = picker.prepare(near: centre, area: area, open: { opened.append($0.name) })
        #expect(picker.isNaming)
        await task?.value
        #expect(opened == ["Vaduz"])
        #expect(!picker.isNaming && !picker.isSelecting)
    }

    @Test("cancelling while the place is named opens nothing")
    func cancelled() async {
        let picker = picker()
        picker.startSelecting()
        var opened = 0
        let task = picker.prepare(near: centre, area: area, open: { _ in opened += 1 })
        picker.cancel()
        #expect(!picker.isNaming && !picker.isSelecting)
        await task?.value
        #expect(opened == 0)
    }

    @Test("starting to frame drops a download still being named, and the framing stays")
    func startingDrops() async {
        let picker = picker()
        var opened = 0
        let task = picker.prepare(near: centre, area: area, open: { _ in opened += 1 })
        picker.startSelecting()
        await task?.value
        #expect(opened == 0 && picker.isSelecting)
    }

    @Test("a second download is ignored while one is named")
    func oneAtATime() async {
        let picker = picker()
        var opened = 0
        let first = picker.prepare(near: centre, area: area, open: { _ in opened += 1 })
        #expect(picker.prepare(near: centre, area: area, open: { _ in opened += 1 }) == nil)
        await first?.value
        #expect(opened == 1)
    }

    @Test("where there can't be an area nothing opens, and the framing stays")
    func noArea() async {
        let picker = picker()
        picker.startSelecting()
        var opened = 0
        await picker.prepare(near: centre, area: { _ in nil }, open: { _ in opened += 1 })?.value
        #expect(opened == 0 && picker.isSelecting && !picker.isNaming)
    }
}
