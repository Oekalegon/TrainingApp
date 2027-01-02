import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("Courses: GPX, elevation and map line (IOS-157)")
struct CourseTests {
    private func gpx(_ body: String) -> Data {
        Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="test" xmlns="http://www.topografix.com/GPX/1/1">\(body)</gpx>
        """.utf8)
    }

    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    // MARK: GPX

    @Test("a track comes first, its segments joined, with heights where the file has them")
    func trackFirst() throws {
        let data = gpx("""
        <rte><name>Route</name><rtept lat="47.20" lon="9.60"/><rtept lat="47.21" lon="9.61"/></rte>
        <trk><name> Lakeside </name>
        <trkseg><trkpt lat="47.10" lon="9.50"><ele>450</ele></trkpt><trkpt lat="47.11" lon="9.51"><ele>460</ele></trkpt></trkseg>
        <trkseg><trkpt lat="47.12" lon="9.52"/><trkpt lat="47.12" lon="9.52"/><trkpt lat="47.13" lon="9.53"><ele>440</ele></trkpt></trkseg>
        </trk>
        """)
        let course = try CourseGPXReader.course(from: data, fileName: "file.gpx", now: now)
        #expect(course.name == "Lakeside")
        #expect(course.source == .gpx)
        #expect(course.modifiedAt == now)
        // The repeated point is left out.
        #expect(course.points.map(\.latitude) == [47.10, 47.11, 47.12, 47.13])
        #expect(course.points.map(\.altitude) == [450, 460, nil, 440])
    }

    @Test("without a track the route is used, and the name falls back to the file's, then the file name")
    func routeAndNames() throws {
        let route = #"<rte><rtept lat="47.20" lon="9.60"/><rtept lat="47.21" lon="9.61"/></rte>"#
        #expect(try CourseGPXReader.course(from: gpx(route), fileName: "Hill Loop.gpx").name == "Hill Loop")
        let named = "<metadata><name>Spring 10K</name></metadata>" + route
        #expect(try CourseGPXReader.course(from: gpx(named), fileName: "x.gpx").name == "Spring 10K")
        #expect(try CourseGPXReader.course(from: gpx(route)).name == "")
        #expect(try CourseGPXReader.course(from: gpx(route)).points.count == 2)
    }

    @Test("a file with no line of two places, or that isn't GPX, is refused with a reason")
    func refuses() {
        #expect(throws: CourseGPXReader.ReadError.noLine) { _ = try CourseGPXReader.course(from: gpx("")) }
        #expect(throws: CourseGPXReader.ReadError.noLine) {
            _ = try CourseGPXReader.course(from: gpx(#"<trk><trkseg><trkpt lat="47.1" lon="9.5"/><trkpt lat="47.1" lon="9.5"/></trkseg></trk>"#))
        }
        #expect(throws: (any Error).self) { _ = try CourseGPXReader.course(from: Data("not xml".utf8)) }
        #expect(CourseGPXReader.ReadError.noLine.errorDescription?.isEmpty == false)
    }

    // MARK: Elevation

    /// A course due north from 47° N, one point every `step` metres, at the heights `altitude` gives.
    private func course(points count: Int, step: Double = 10, altitude: (Double) -> Double?) -> Course {
        let degreesPerMeter = 1 / (6_371_008.8 * .pi / 180)
        return Course(
            name: "Test",
            points: (0..<count).map { index in
                let distance = Double(index) * step
                return CoursePoint(latitude: 47 + distance * degreesPerMeter, longitude: 9, altitude: altitude(distance))
            },
            source: .gpx, modifiedAt: now)
    }

    @Test("a climb of 50 m over 500 m then flat: the figures, the climb on the distance axis and the grade zones")
    func climbAndFlat() throws {
        // 0 to 500 m rises 10 % to 50 m, then 500 m flat.
        let course = course(points: 101) { $0 <= 500 ? $0 * 0.1 : 50 }
        let elevation = try #require(CourseElevation.make(course: course))
        #expect(abs(elevation.distanceMeters - 1000) < 1)
        #expect(abs(elevation.stats.gainMeters - 50) < 0.5)
        #expect(elevation.stats.lossMeters == 0)
        #expect(elevation.stats.minMeters == 0 && elevation.stats.maxMeters == 50)
        #expect(elevation.medianMeters == 50)
        #expect(elevation.descents.isEmpty)
        let climb = try #require(elevation.climbs.first)
        #expect(elevation.climbs.count == 1)
        #expect(abs(climb.heightMeters - 50) < 1)
        #expect(abs(climb.grade - 0.1) < 0.01)
        // The span is in metres along the course.
        #expect(climb.span.lowerBound < 20 && abs(climb.span.upperBound - 500) < 20)
        // About 500 m in the 10 % zone and 500 m flat.
        let meters = Dictionary(uniqueKeysWithValues: elevation.zones.map { ($0.zone, $0.meters) })
        #expect(abs((meters[ActivityGradeZone(grade: 0.1)] ?? 0) - 500) < 40)
        #expect(abs((meters[ActivityGradeZone(grade: 0)] ?? 0) - 500) < 40)
        #expect(elevation.zones.count == ActivityGradeZone.allCases.count)
        // Grades of the readings: steep on the climb, flat after it.
        #expect(abs((elevation.point(atDistance: 250)?.grade ?? 0) - 0.1) < 0.01)
        #expect(elevation.point(atDistance: 800)?.grade == 0)
        #expect(elevation.point(atDistance: 1100) == nil)
        #expect(!elevation.fills.isEmpty)
        #expect(elevation.span(ofClimb: 0) == climb.span)
        #expect(elevation.span(ofClimb: 5) == nil)
    }

    @Test("the average grade uphill and downhill are taken apart, and flat ground is left out")
    func averageGrades() throws {
        // 500 m up 10 %, 500 m down 10 %, 500 m flat: a net grade of 0. Smoothing rounds off the crest and foot.
        let hill = try #require(CourseElevation.make(course: course(points: 151) {
            $0 <= 500 ? $0 * 0.1 : max(100 - $0 * 0.1, 0)
        }))
        #expect(abs(try #require(hill.uphillGrade) - 0.1) < 0.005)
        #expect(abs(try #require(hill.downhillGrade) + 0.1) < 0.01)
        let flat = try #require(CourseElevation.make(course: course(points: 51) { _ in 10 }))
        #expect(flat.uphillGrade == nil && flat.downhillGrade == nil)
        let english = Locale(identifier: "en_US")
        #expect(CourseElevation.gradeText(0.0843, locale: english) == "8.4 %")
        #expect(CourseElevation.gradeText(-0.072, locale: english) == "−7.2 %")
        #expect(CourseElevation.gradeText(nil) == "–")
    }

    @Test("no average grade for ground under 1 %, or for less than 50 m of slope")
    func averageGradeCutOffs() throws {
        let nearlyFlat = try #require(CourseElevation.make(course: course(points: 101) { $0 * 0.008 }))
        #expect(nearlyFlat.uphillGrade == nil && nearlyFlat.downhillGrade == nil)
        // A bump of 20 m in 1 km of flat: too short to give a grade.
        let bump = try #require(CourseElevation.make(course: course(points: 101) { $0 == 500 ? 1 : 0 }))
        #expect(bump.uphillGrade == nil && bump.downhillGrade == nil)
    }

    @Test("points far apart don't split the course, and a long course is averaged down")
    func sparseAndLong() throws {
        // Points 200 m apart: ElevationStats would split at a silence of a minute if distance stood for time.
        let sparse = try #require(CourseElevation.make(course: course(points: 6, step: 200) { $0 * 0.05 }))
        #expect(abs(sparse.stats.gainMeters - 50) < 0.5)
        let long = try #require(CourseElevation.make(course: course(points: 5_001, step: 5) { _ in 10 }))
        #expect(long.points.count <= ActivityChartData.maximumPoints)
        #expect(long.points.map(\.distance) == long.points.map(\.distance).sorted())
    }

    @Test("a course down 10 % has a descent, no climb, and says which row is highlighted")
    func descent() throws {
        let elevation = try #require(CourseElevation.make(course: course(points: 51) { 100 - $0 * 0.1 }))
        #expect(elevation.climbs.isEmpty)
        let descent = try #require(elevation.descents.first)
        #expect(descent.isDescent && abs(descent.heightMeters - 50) < 1)
        #expect(abs(elevation.stats.lossMeters - 50) < 0.5 && elevation.stats.gainMeters == 0)
        #expect(elevation.spokenHighlight(ofClimb: 0) == ", downhill 1 highlighted")
        #expect(elevation.spokenHighlight(ofClimb: 1) == "")
        #expect(elevation.spokenHighlight(ofClimb: nil) == "")
    }

    @Test("no elevation without heights at every point, or without a line")
    func noElevation() {
        #expect(CourseElevation.make(course: course(points: 10) { $0 < 50 ? 10 : nil }) == nil)
        #expect(CourseElevation.make(course: course(points: 1) { _ in 10 }) == nil)
        #expect(CourseElevation.make(course: course(points: 3, step: 0) { _ in 10 }) == nil)
    }

    // MARK: Map line

    @Test("the map line has the course's valid points and name, and needs two")
    func routeLine() throws {
        var course = course(points: 3) { $0 }
        course.points.append(CoursePoint(latitude: .nan, longitude: 9))
        let route = try #require(CourseRouteLine.make(course))
        #expect(route.points.count == 3)
        #expect(route.name == "Test")
        #expect(abs(route.length - 20) < 0.5)
        #expect(CourseRouteLine.make(self.course(points: 1) { _ in nil }) == nil)
    }

    @Test("the marker is placed by its share of the course, and not outside it")
    func markerPosition() throws {
        let line = try #require(CourseRouteLine.make(course(points: 11) { _ in 0 }))
        // The map line is about 100 m; a course length of 200 m puts 100 m halfway.
        let half = try #require(CourseRouteLine.coordinate(atDistance: 100, ofCourseLength: 200, on: line))
        let expected = line.coordinate(atDistance: line.length / 2)
        #expect(abs(half.latitude - expected.latitude) < 1e-9)
        #expect(CourseRouteLine.coordinate(atDistance: 250, ofCourseLength: 200, on: line) == nil)
        #expect(CourseRouteLine.coordinate(atDistance: -1, ofCourseLength: 200, on: line) == nil)
        #expect(CourseRouteLine.coordinate(atDistance: 0, ofCourseLength: 0, on: line) == nil)
    }

    @Test("a picked stretch is placed by its share of the course, with its ends between points (MAC-112)")
    func stretchPosition() throws {
        let line = try #require(CourseRouteLine.make(course(points: 11) { _ in 0 }))
        // The map line is about 100 m; a course length of 200 m puts 50 to 150 m at a quarter to three quarters.
        let stretch = CourseRouteLine.coordinates(fromDistance: 50, to: 150, ofCourseLength: 200, on: line)
        let first = try #require(stretch.first), last = try #require(stretch.last)
        #expect(abs(first.latitude - line.coordinate(atDistance: line.length / 4).latitude) < 1e-9)
        #expect(abs(last.latitude - line.coordinate(atDistance: line.length * 3 / 4).latitude) < 1e-9)
        #expect(stretch.count == 7)
        #expect(CourseRouteLine.coordinates(fromDistance: 300, to: 400, ofCourseLength: 200, on: line).isEmpty)
        #expect(CourseRouteLine.coordinates(fromDistance: 0, to: 10, ofCourseLength: 0, on: line).isEmpty)
    }

    @MainActor
    @Test("a course's map keeps where its missing map comes from, and needs a line")
    func courseMap() throws {
        let (library, _) = try MapTestSupport.library()
        let map = try #require(RouteMapViewModel.courseMap(for: course(points: 3) { _ in 0 }, library: library, supply: .askedOfMac))
        #expect(map.supply == .askedOfMac)
        #expect(map.route.points.count == 3)
        #expect(RouteMapViewModel.courseMap(for: course(points: 1) { _ in 0 }, library: library, supply: .fixed) == nil)
    }
}
