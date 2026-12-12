import Foundation
import GeoCore
import MapRender
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("Drawing a course on the map (IOS-162)")
struct CourseDrawingTests {
    private let today = Date(timeIntervalSince1970: 1_700_000_000)

    private func place(_ north: Double, _ east: Double) -> Coordinate {
        Coordinate(latitude: 60 + north * 0.001, longitude: 10 + east * 0.002)
    }

    /// A path finder that goes by way of a corner: north first, then east, so a leg along the paths is told from a
    /// straight one. It moves the end a little, as snapping onto a path does.
    private static let corner: CourseDrawing.PathFinder = { start, end in
        let snapped = Coordinate(latitude: end.latitude + 0.00001, longitude: end.longitude)
        return [start, Coordinate(latitude: snapped.latitude, longitude: start.longitude), snapped]
    }

    private func drawn(_ places: [Coordinate], pathFinder: CourseDrawing.PathFinder? = nil) async -> CourseDrawing {
        let drawing = CourseDrawing(pathFinder: pathFinder)
        for place in places { drawing.add(place) }
        await drawing.settled()
        return drawing
    }

    private var viewport: MapViewport {
        MapViewport(center: place(1, 1), zoom: 15, width: 400, height: 600)
    }

    // MARK: Adding

    @Test("without paths each point is joined by a straight line, and the length adds up")
    func straight() async {
        let drawing = await drawn([place(0, 0), place(1, 0), place(1, 1)])
        #expect(drawing.anchors.count == 3)
        #expect(drawing.points.count == 3)
        let expected = place(0, 0).distance(to: place(1, 0)) + place(1, 0).distance(to: place(1, 1))
        #expect(abs(drawing.distance - expected) < 0.01)
        #expect(drawing.state.legs.map(\.kind) == [.straight, .straight])
    }

    @Test("along the paths a leg goes the path's way, and the point is put on the path")
    func alongPaths() async {
        let drawing = await drawn([place(0, 0), place(1, 1)], pathFinder: Self.corner)
        #expect(drawing.state.legs.map(\.kind) == [.path])
        #expect(drawing.points.count == 3, "start, corner, end")
        #expect(drawing.anchors[1].coordinate.latitude == place(1, 1).latitude + 0.00001)
    }

    @Test("with Follow Paths off, or where there's no path, a leg is straight")
    func straightWhenAsked() async {
        let drawing = CourseDrawing(pathFinder: Self.corner)
        drawing.followsPaths = false
        drawing.add(place(0, 0))
        drawing.add(place(1, 1))
        await drawing.settled()
        #expect(drawing.state.legs.map(\.kind) == [.straight])
        let none = await drawn([place(0, 0), place(1, 1)], pathFinder: { _, _ in nil })
        #expect(none.state.legs.map(\.kind) == [.straight])
    }

    @Test("Follow Paths counts as it was at the tap, not when the queued change runs")
    func followsAtTap() async {
        let drawing = CourseDrawing(pathFinder: Self.corner)
        drawing.add(place(0, 0))
        drawing.add(place(1, 1))
        drawing.followsPaths = false
        drawing.add(place(2, 2))
        await drawing.settled()
        #expect(drawing.state.legs.map(\.kind) == [.path, .straight])
    }

    @Test("one point is a line of one place, with no length; two make a course")
    func onePoint() async {
        let drawing = await drawn([place(0, 0)])
        #expect(drawing.points.count == 1)
        #expect(drawing.distance == 0)
        #expect(!drawing.canSave)
        drawing.add(place(1, 0))
        await drawing.settled()
        #expect(drawing.canSave)
    }

    // MARK: Moving and deleting

    @Test("moving a point finds the legs on both sides of it again")
    func move() async {
        let drawing = await drawn([place(0, 0), place(1, 0), place(2, 0)])
        drawing.move(1, to: place(1, 1))
        await drawing.settled()
        #expect(drawing.anchors.map(\.coordinate) == [place(0, 0), place(1, 1), place(2, 0)])
        #expect(drawing.state.legs[0].points.last.map(CourseDrawing.coordinate) == place(1, 1))
        #expect(drawing.state.legs[1].points.first.map(CourseDrawing.coordinate) == place(1, 1))
    }

    @Test("deleting a point in the middle joins its neighbours; the ends and the only point go too")
    func delete() async {
        let drawing = await drawn([place(0, 0), place(1, 0), place(2, 0), place(3, 0)])
        drawing.delete(1)
        await drawing.settled()
        #expect(drawing.anchors.map(\.coordinate) == [place(0, 0), place(2, 0), place(3, 0)])
        #expect(drawing.state.legs.count == 2)
        #expect(drawing.state.legs[0].points.map(CourseDrawing.coordinate) == [place(0, 0), place(2, 0)])
        drawing.delete(0)
        drawing.delete(1)
        await drawing.settled()
        #expect(drawing.anchors.map(\.coordinate) == [place(2, 0)])
        #expect(drawing.state.legs.isEmpty)
        drawing.delete(0)
        await drawing.settled()
        #expect(drawing.anchors.isEmpty)
    }

    @Test("undo and redo go back and forth one change at a time; a new change drops what could be redone")
    func undo() async {
        let drawing = await drawn([place(0, 0), place(1, 0), place(2, 0)])
        #expect(drawing.canUndo && !drawing.canRedo)
        drawing.undo()
        #expect(drawing.anchors.count == 2)
        drawing.undo()
        drawing.undo()
        #expect(drawing.anchors.isEmpty && !drawing.canUndo)
        drawing.redo()
        drawing.redo()
        #expect(drawing.anchors.count == 2 && drawing.canRedo)
        drawing.add(place(5, 5))
        await drawing.settled()
        #expect(!drawing.canRedo)
        #expect(drawing.anchors.last?.coordinate == place(5, 5))
    }

    // MARK: Taps

    @Test("a tap adds a point; a tap on a point selects it, and the next tap moves it there")
    func taps() async {
        let drawing = CourseDrawing(pathFinder: nil)
        drawing.tap(place(0, 0), in: viewport)
        await drawing.settled()
        drawing.tap(place(2, 2), in: viewport)
        await drawing.settled()
        #expect(drawing.anchors.count == 2 && drawing.selected == nil)
        // A few metres off the first point is on it, at zoom 15.
        drawing.tap(Coordinate(latitude: place(0, 0).latitude + 0.00002, longitude: place(0, 0).longitude), in: viewport)
        #expect(drawing.selected == 0)
        drawing.tap(place(0, 1), in: viewport)
        await drawing.settled()
        #expect(drawing.selected == nil)
        #expect(drawing.anchors.map(\.coordinate) == [place(0, 1), place(2, 2)])
        // Tapping a selected point again lets it go.
        drawing.tap(place(2, 2), in: viewport)
        drawing.tap(place(2, 2), in: viewport)
        #expect(drawing.selected == nil)
        #expect(drawing.anchors.count == 2)
    }

    @Test("Delete Point removes the selected point, and nothing without one")
    func deleteSelected() async {
        let drawing = await drawn([place(0, 0), place(1, 0)])
        drawing.deleteSelected()
        await drawing.settled()
        #expect(drawing.anchors.count == 2)
        drawing.selected = 0
        drawing.deleteSelected()
        await drawing.settled()
        #expect(drawing.anchors.map(\.coordinate) == [place(1, 0)])
        #expect(drawing.selected == nil)
    }

    // MARK: Climb

    @Test("the climb adds up the rises when every point has a height, and is unknown otherwise")
    func climb() {
        let points = [10.0, 30, 20, 25].enumerated().map { CoursePoint(latitude: 60 + Double($0.offset) * 0.001, longitude: 10, altitude: $0.element) }
        #expect(CourseDrawing.climb(of: points) == 25)
        var gap = points
        gap[2].altitude = nil
        #expect(CourseDrawing.climb(of: gap) == nil)
        #expect(CourseDrawing.climb(of: [points[0]]) == nil)
    }

    // MARK: Editing a course

    /// A course north 1.5 km, then a corner, then east 1.1 km, points every ~100 m, with heights.
    private var imported: Course {
        var points = (0...15).map { CoursePoint(latitude: 60 + Double($0) * 0.0009, longitude: 10, altitude: Double($0)) }
        points += (1...10).map { CoursePoint(latitude: 60 + 15 * 0.0009, longitude: 10 + Double($0) * 0.002, altitude: 15) }
        return Course(name: "Hill", points: points, source: .gpx, modifiedAt: today)
    }

    @Test("an imported course is drawn with its ends, its turns and a point at least every 500 m, and its own line")
    func editing() {
        let course = imported
        let drawing = CourseDrawing.editing(course, pathFinder: nil)
        #expect(drawing.points == course.points)
        #expect(drawing.anchors.first?.coordinate == CourseDrawing.coordinate(course.points[0]))
        #expect(drawing.anchors.last?.coordinate == CourseDrawing.coordinate(course.points[25]))
        #expect(drawing.anchors.contains { $0.coordinate == CourseDrawing.coordinate(course.points[15]) }, "the corner")
        #expect(drawing.state.legs.allSatisfy { $0.kind == .recorded })
        #expect(drawing.state.legs.allSatisfy { CourseDrawing.distance(of: $0.points) <= CourseDrawing.longestEditedLeg + 120 })
        #expect(drawing.climb == 15)
        #expect(!drawing.hasChanges)
    }

    @Test("changing an edited course keeps its id and source, and its line where it wasn't changed")
    func editedCourse() async throws {
        let course = imported
        let drawing = CourseDrawing.editing(course, pathFinder: nil)
        let last = drawing.anchors.count - 1
        drawing.move(last, to: place(20, 20))
        await drawing.settled()
        let changed = try #require(drawing.course(named: "Hill 2", now: today))
        #expect(changed.id == course.id)
        #expect(changed.source == .gpx)
        #expect(changed.name == "Hill 2")
        #expect(changed.points.last.map(CourseDrawing.coordinate) == place(20, 20))
        #expect(Array(changed.points.prefix(16)) == Array(course.points.prefix(16)), "the first legs as they were")
        #expect(drawing.climb == nil, "a drawn leg has no heights yet")
    }

    @Test("a new drawing is a drawn course; fewer than two points is none")
    func newCourse() async throws {
        #expect(CourseDrawing(pathFinder: nil).course(named: "x", now: today) == nil)
        let drawing = await drawn([place(0, 0), place(1, 0)])
        let course = try #require(drawing.course(named: "Loop", now: today))
        #expect(course.source == .drawn)
        #expect(course.points.count == 2)
    }

    // MARK: Saving

    @Test("saving adds a new course, and saves an edited one in its place")
    func save() async throws {
        let store = InMemoryStore()
        let model = TrainingModel(
            stores: StoreSet(
                activityStore: store, planStore: store, workoutStore: store, cycleStore: store, raceStore: store,
                athleteStore: store, trainingPlanStore: store, routeStore: store, courseStore: store),
            athlete: .fixture(timeZoneIdentifier: "UTC"))
        let courses = CoursesViewModel(model: model)
        let drawing = await drawn([place(0, 0), place(1, 0)])
        let saved = try #require(await courses.saveDrawing(drawing, named: "Loop", asOf: today))
        #expect(model.courses.map(\.name) == ["Loop"])
        let edit = CourseDrawing.editing(saved, pathFinder: nil)
        edit.add(place(2, 0))
        await edit.settled()
        _ = try #require(await courses.saveDrawing(edit, named: "Longer Loop", asOf: today))
        #expect(model.courses.map(\.name) == ["Longer Loop"])
        #expect(try await model.course(id: saved.id)?.points.count == 3)
        #expect(await courses.saveDrawing(CourseDrawing(pathFinder: nil), named: "None", asOf: today) == nil)
        #expect(courses.errorMessage != nil)
    }

    // MARK: Plan

    @Test("the drawing looks at the course being changed, else at the maps, else nowhere")
    func firstView() throws {
        let view = try #require(CourseDrawingPlan.view(of: [place(0, 0), place(10, 10)], mapBounds: [], viewSize: CGSize(width: 400, height: 600)))
        #expect(abs(view.center.latitude - place(5, 5).latitude) < 0.001)
        #expect(view.zoom > 10 && view.zoom <= 17)
        let single = try #require(CourseDrawingPlan.view(of: [place(0, 0)], mapBounds: [], viewSize: CGSize(width: 400, height: 600)))
        #expect(single.zoom == 15, "a neighbourhood round one point")
        #expect(CourseDrawingPlan.view(of: [], mapBounds: [], viewSize: CGSize(width: 400, height: 600)) == nil)
    }

    @Test("the hint says what a tap does now")
    func hint() {
        #expect(CourseDrawingPlan.hint(anchorCount: 0, selected: nil).contains("starts"))
        #expect(CourseDrawingPlan.hint(anchorCount: 2, selected: nil).contains("add"))
        #expect(CourseDrawingPlan.hint(anchorCount: 2, selected: 1).contains("move"))
    }

    @Test("the path finder reads an area round both points, wide enough for a way round")
    func pathFinderBox() {
        let box = CoursePathFinder.box(around: place(0, 0), place(1, 1), margin: 1_000)
        #expect(box.contains(place(0, 0)) && box.contains(place(1, 1)))
        #expect(box.north - place(1, 1).latitude > 0.008)
        let wider = CoursePathFinder.box(around: place(0, 0), place(1, 1), margin: 2_000)
        #expect(CoursePathFinder.box(wider, contains: box))
        #expect(!CoursePathFinder.box(box, contains: wider))
    }
}
