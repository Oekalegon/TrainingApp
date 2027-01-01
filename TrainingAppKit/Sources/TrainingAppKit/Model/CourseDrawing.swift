import Foundation
import GeoCore
import MapRender
import Observation
import TrainingCore

/// A course being drawn or edited on the map (IOS-162): points the athlete puts down, joined by legs that follow the paths
/// or run straight, moved, deleted, undone and redone, with the distance and climb as it goes.
///
/// A leg follows the paths when ``followsPaths`` is on and the map has paths there (``CoursePathFinder``); otherwise, or
/// when no way is found, it is a straight line, for a trail that isn't on the map. A course that is edited keeps its own
/// line between the points it is given (``editing(_:pathFinder:)``): a leg changes only when one of its two points moves,
/// or is deleted.
///
/// A tap on the map adds a point at the end, or, while a point is selected (tapped on), moves that point there
/// (``tap(_:in:)``): dragging a point isn't in GeoMapKit yet (question 72), so a point is moved in two taps.
///
/// Every change is one step of undo. Routing is asynchronous: a change takes effect once its legs are found, and changes
/// wait for each other (``isRouting``), so that two quick taps make two points in their order.
@Observable @MainActor
final class CourseDrawing {
    /// A point the athlete put down, or of a course being edited.
    struct Anchor: Equatable, Sendable {
        var coordinate: Coordinate
        /// Its height, when known: of an edited course's points; a drawn point has none until heights come (IOS-163).
        var altitude: Double?
    }

    /// How a leg runs.
    enum LegKind: Equatable, Sendable {
        /// Along the paths of the map.
        case path
        /// Straight from point to point.
        case straight
        /// As the course being edited had it.
        case recorded
    }

    /// The line from one anchor to the next, both included.
    struct Leg: Equatable, Sendable {
        var kind: LegKind
        var points: [CoursePoint]
    }

    /// The whole drawing, which undo and redo go back and forth between.
    struct State: Equatable, Sendable {
        var anchors: [Anchor] = []
        /// One fewer than the anchors: leg `i` runs from anchor `i` to anchor `i + 1`.
        var legs: [Leg] = []
    }

    /// Finds the way along the paths between two places; `nil` when there is none (then the leg is straight).
    typealias PathFinder = @Sendable (Coordinate, Coordinate) async -> [Coordinate]?

    private(set) var state = State()
    private var undoStack: [State] = []
    private var redoStack: [State] = []
    /// Whether a new or moved point is joined along the paths; off draws straight lines.
    var followsPaths = true
    /// The point tapped on, which the next tap on the map moves and Delete Point removes; `nil` adds the next tap.
    var selected: Int?
    /// Whether a change is waiting for its legs.
    private(set) var isRouting = false
    /// The changes asked for that haven't taken effect yet.
    var pendingChanges: Int { queue.count + (isRouting ? 1 : 0) }
    /// The changes not yet done, in order.
    private var queue: [@MainActor () async -> Void] = []
    /// `nil` where there is no map with paths: every leg is then straight. Set once the maps are open.
    var pathFinder: PathFinder?
    /// The height of a place from the map blocks' height grids (IOS-163), for the climb while drawing; `nil`, or a
    /// place without a grid, leaves a drawn point without a height.
    var heights: (@Sendable (Coordinate) async -> Double?)?
    /// The course being edited; `nil` for a new one.
    let original: Course?
    /// The id a new course is saved with, so that saving it again changes it rather than adding another.
    let newCourseID = UUID()
    /// Called after every change of the line, undo and redo included.
    var didChange: (@MainActor () -> Void)?

    /// - Parameter pathFinder: `nil` where there is no map with paths: every leg is then straight.
    init(pathFinder: PathFinder?, original: Course? = nil) {
        self.pathFinder = pathFinder
        self.original = original
    }

    // MARK: - What is shown

    var anchors: [Anchor] { state.anchors }
    /// The line, from the first point to the last.
    var points: [CoursePoint] {
        var all: [CoursePoint] = []
        for leg in state.legs {
            all.append(contentsOf: all.isEmpty ? leg.points : Array(leg.points.dropFirst()))
        }
        if all.isEmpty, let only = state.anchors.first {
            all = [CoursePoint(latitude: only.coordinate.latitude, longitude: only.coordinate.longitude, altitude: only.altitude)]
        }
        return all
    }

    /// The length, in metres.
    var distance: Double { Self.distance(of: points) }

    /// The metres climbed, when every point has a height; `nil` while some have none (drawn legs, until IOS-163).
    var climb: Double? { Self.climb(of: points) }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    /// A course needs two points.
    var canSave: Bool { state.anchors.count >= 2 && !isRouting }
    /// Whether anything changed since the drawing was opened.
    var hasChanges: Bool { canUndo }

    static func distance(of points: [CoursePoint]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { total, pair in
            total + Self.coordinate(pair.0).distance(to: Self.coordinate(pair.1))
        }
    }

    static func climb(of points: [CoursePoint]) -> Double? {
        guard points.count >= 2 else { return nil }
        var total = 0.0
        for (first, second) in zip(points, points.dropFirst()) {
            guard let low = first.altitude, let high = second.altitude else { return nil }
            total += max(0, high - low)
        }
        return total
    }

    static func coordinate(_ point: CoursePoint) -> Coordinate {
        Coordinate(latitude: point.latitude, longitude: point.longitude)
    }

    // MARK: - Changes

    /// Puts a point at the end of the line.
    func add(_ coordinate: Coordinate) {
        let follows = followsPaths
        enqueue { [self] in
            var next = state
            if let last = next.anchors.last {
                let (leg, end) = await leg(from: last, to: Anchor(coordinate: coordinate), follows: follows)
                next.anchors.append(end)
                next.legs.append(leg)
            } else {
                next.anchors.append(Anchor(coordinate: coordinate))
            }
            commit(next)
        }
    }

    /// Moves the point at `index` to `coordinate`; the legs on either side of it are found anew.
    func move(_ index: Int, to coordinate: Coordinate) {
        let follows = followsPaths
        enqueue { [self] in
            guard state.anchors.indices.contains(index) else { return }
            var next = state
            var moved = Anchor(coordinate: coordinate)
            if index > 0 {
                let (leg, end) = await leg(from: next.anchors[index - 1], to: moved, follows: follows)
                next.legs[index - 1] = leg
                moved = end
            }
            if index < next.anchors.count - 1 {
                let (leg, _) = await leg(from: moved, to: next.anchors[index + 1], follows: follows)
                next.legs[index] = leg
            }
            next.anchors[index] = moved
            commit(next)
        }
    }

    /// Takes the point at `index` out; its two neighbours are joined by a leg found anew.
    func delete(_ index: Int) {
        let follows = followsPaths
        enqueue { [self] in
            guard state.anchors.indices.contains(index) else { return }
            var next = state
            if next.anchors.count == 1 {
                next = State()
            } else if index == 0 {
                next.anchors.removeFirst()
                next.legs.removeFirst()
            } else if index == next.anchors.count - 1 {
                next.anchors.removeLast()
                next.legs.removeLast()
            } else {
                let (leg, _) = await leg(from: next.anchors[index - 1], to: next.anchors[index + 1], follows: follows)
                next.anchors.remove(at: index)
                next.legs.replaceSubrange((index - 1)...index, with: [leg])
            }
            commit(next)
            selected = nil
        }
    }

    /// How near a tap must be to a point, in screen points, to be on it: a fingertip.
    static let tapTolerance = 22.0

    /// A tap on the map at `coordinate`: on a point, selects it (or lets it go, when it was selected already); elsewhere,
    /// moves the selected point there, or adds a point at the end when none is selected.
    func tap(_ coordinate: Coordinate, in viewport: MapViewport) {
        if let index = Self.anchor(near: coordinate, among: state.anchors.map(\.coordinate), in: viewport) {
            selected = selected == index ? nil : index
        } else if let selected {
            self.selected = nil
            move(selected, to: coordinate)
        } else {
            add(coordinate)
        }
    }

    /// The index of the point nearest `coordinate` on the screen, within ``tapTolerance``, or `nil`.
    static func anchor(near coordinate: Coordinate, among anchors: [Coordinate], in viewport: MapViewport) -> Int? {
        let tapped = viewport.screenPoint(for: coordinate)
        var nearest: (index: Int, distance: Double)?
        for (index, anchor) in anchors.enumerated() {
            let point = viewport.screenPoint(for: anchor)
            let distance = ((point.x - tapped.x) * (point.x - tapped.x) + (point.y - tapped.y) * (point.y - tapped.y)).squareRoot()
            if distance <= tapTolerance, distance < (nearest?.distance ?? .infinity) { nearest = (index, distance) }
        }
        return nearest?.index
    }

    /// Deletes the selected point.
    func deleteSelected() {
        guard let selected else { return }
        delete(selected)
    }

    func undo() {
        guard !isRouting, let previous = undoStack.popLast() else { return }
        redoStack.append(state)
        state = previous
        selected = nil
        didChange?()
    }

    func redo() {
        guard !isRouting, let next = redoStack.popLast() else { return }
        undoStack.append(state)
        state = next
        selected = nil
        didChange?()
    }

    /// Waits for the changes that are queued, for tests and for saving.
    func settled() async {
        while isRouting { await Task.yield() }
    }

    private func commit(_ next: State) {
        guard next != state else { return }
        undoStack.append(state)
        redoStack.removeAll()
        state = next
        didChange?()
    }

    private func enqueue(_ change: @escaping @MainActor () async -> Void) {
        queue.append(change)
        guard !isRouting else { return }
        isRouting = true
        Task {
            while !queue.isEmpty {
                let next = queue.removeFirst()
                await next()
            }
            isRouting = false
        }
    }

    /// The leg from `start` to `end`, and where `end` lies on it: on the path, when the leg follows one.
    ///
    /// - Parameter follows: Follow Paths as it was when the change was asked for, not when its turn in the queue came.
    private func leg(from start: Anchor, to end: Anchor, follows: Bool) async -> (Leg, Anchor) {
        let a = start.coordinate, b = end.coordinate
        if follows, let pathFinder, let path = await pathFinder(a, b), path.count >= 2, let last = path.last {
            // The tapped place is moved onto the path; the start is where it was put, so a short piece joins it to the path.
            var line = [a]
            for coordinate in path where line.last != coordinate { line.append(coordinate) }
            var points = line.map { CoursePoint(latitude: $0.latitude, longitude: $0.longitude) }
            points[0].altitude = start.altitude
            let end = Anchor(coordinate: last, altitude: await height(at: last))
            return (Leg(kind: .path, points: await withHeights(points)), end)
        }
        let points = [
            CoursePoint(latitude: a.latitude, longitude: a.longitude, altitude: start.altitude),
            CoursePoint(latitude: b.latitude, longitude: b.longitude, altitude: end.altitude),
        ]
        var found = end
        if found.altitude == nil { found.altitude = await height(at: b) }
        return (Leg(kind: .straight, points: await withHeights(points)), found)
    }

    private func height(at coordinate: Coordinate) async -> Double? {
        guard let heights else { return nil }
        return await heights(coordinate)
    }

    /// The points with the heights the grids have where they had none. A straight leg gets points between its ends
    /// as well, every ``straightHeightSpacing`` metres, so that its climb follows the ground and not only its ends.
    private func withHeights(_ points: [CoursePoint]) async -> [CoursePoint] {
        guard heights != nil else { return points }
        var result: [CoursePoint] = []
        for (index, point) in points.enumerated() {
            if index > 0, points.count == 2 {
                let from = Self.coordinate(points[0]), to = Self.coordinate(point)
                let steps = Int(from.distance(to: to) / Self.straightHeightSpacing)
                if steps > 0 {
                    for step in 1...steps {
                        let share = Double(step) / Double(steps + 1)
                        let between = Coordinate(
                            latitude: from.latitude + (to.latitude - from.latitude) * share,
                            longitude: from.longitude + (to.longitude - from.longitude) * share)
                        result.append(CoursePoint(latitude: between.latitude, longitude: between.longitude, altitude: await height(at: between)))
                    }
                }
            }
            var point = point
            if point.altitude == nil { point.altitude = await height(at: Self.coordinate(point)) }
            result.append(point)
        }
        return result
    }

    /// Metres between the points put on a straight leg for its heights: about two samples of the elevation model.
    static let straightHeightSpacing = 60.0

    // MARK: - Editing a course, and saving

    /// The drawing of `course`: points along its line, a few hundred metres apart or where it turns, with its own line
    /// between them, so it can be changed where the athlete wants and is kept as it was elsewhere.
    static func editing(_ course: Course, pathFinder: PathFinder?) -> CourseDrawing {
        let drawing = CourseDrawing(pathFinder: pathFinder, original: course)
        drawing.state = state(of: course.points.filter(\.hasValidCoordinate))
        return drawing
    }

    /// The most metres between two points of an edited course; more points than the turns alone give, so a straight
    /// stretch can still be changed in its middle.
    static let longestEditedLeg = 500.0
    /// How far a line may lie from the points kept, in metres, where the edited course turns.
    static let turnTolerance = 15.0

    static func state(of points: [CoursePoint]) -> State {
        guard points.count >= 2 else {
            return State(anchors: points.map { Anchor(coordinate: coordinate($0), altitude: $0.altitude) }, legs: [])
        }
        var kept = Set(turns(in: points, tolerance: turnTolerance))
        // A point at least every `longestEditedLeg` metres.
        var since = 0.0
        for index in points.indices.dropFirst() {
            since += coordinate(points[index - 1]).distance(to: coordinate(points[index]))
            if kept.contains(index) {
                since = 0
            } else if since >= longestEditedLeg {
                kept.insert(index)
                since = 0
            }
        }
        let indices = kept.sorted()
        var state = State()
        state.anchors = indices.map { Anchor(coordinate: coordinate(points[$0]), altitude: points[$0].altitude) }
        state.legs = zip(indices, indices.dropFirst()).map { Leg(kind: .recorded, points: Array(points[$0...$1])) }
        return state
    }

    /// The indexes of the points where the line turns more than `tolerance` metres off a straight line (Douglas-Peucker),
    /// the first and last included.
    static func turns(in points: [CoursePoint], tolerance: Double) -> [Int] {
        guard points.count > 2 else { return Array(points.indices) }
        var keep = Array(repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        var stack = [(0, points.count - 1)]
        // Metres on a flat map round the first point: close enough over the length of a course.
        let origin = coordinate(points[0])
        let east = 111_320.0 * cos(origin.latitude * .pi / 180), north = 111_320.0
        func flat(_ point: CoursePoint) -> (Double, Double) {
            ((point.longitude - origin.longitude) * east, (point.latitude - origin.latitude) * north)
        }
        let flats = points.map(flat)
        while let (first, last) = stack.popLast() {
            guard last > first + 1 else { continue }
            let (ax, ay) = flats[first], (bx, by) = flats[last]
            let dx = bx - ax, dy = by - ay, length = (dx * dx + dy * dy).squareRoot()
            var farthest = first, most = 0.0
            for index in (first + 1)..<last {
                let (px, py) = flats[index]
                let off = length > 0
                    ? abs(dy * px - dx * py + bx * ay - by * ax) / length
                    : ((px - ax) * (px - ax) + (py - ay) * (py - ay)).squareRoot()
                if off > most { most = off; farthest = index }
            }
            if most > tolerance {
                keep[farthest] = true
                stack.append((first, farthest))
                stack.append((farthest, last))
            }
        }
        return keep.indices.filter { keep[$0] }
    }

    /// The course of the drawing: a new one, drawn, or the edited one with its new line and name.
    func course(named name: String, now: Date) -> Course? {
        let line = points
        guard line.count >= 2 else { return nil }
        if var course = original {
            course.name = name
            course.points = line
            course.modifiedAt = now
            return course
        }
        return Course(id: newCourseID, name: name, points: line, source: .drawn, modifiedAt: now)
    }
}
