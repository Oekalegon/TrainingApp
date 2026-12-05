import Foundation
import SwiftUI
import Testing
@testable import TrainingAppKit

@MainActor
@Suite("Zone names on the Form charts (IOS-100)")
struct ZoneBandLabelsTests {
    private let radius = RaceChartMarkers.markerSize / 2
    private let width = ZoneBandLabels.labelWidth

    @Test("a name stays at the trailing edge when no race circle is in its way")
    func noMarkerInTheWay() {
        #expect(ZoneBandLabels.trailingEdge(from: 300, avoiding: []) == 300)
        #expect(ZoneBandLabels.trailingEdge(from: 300, avoiding: [100]) == 300)
        // Only touching the name's left side.
        #expect(ZoneBandLabels.trailingEdge(from: 300, avoiding: [300 - width - radius]) == 300)
    }

    @Test("a name moves to the left of a race circle it would overlap")
    func oneMarker() {
        #expect(ZoneBandLabels.trailingEdge(from: 300, avoiding: [289]) == 289 - radius)
        #expect(ZoneBandLabels.trailingEdge(from: 300, avoiding: [250]) == 250 - radius)
    }

    @Test("a name moves past every circle it runs into, in whatever order the races come")
    func severalMarkers() {
        #expect(ZoneBandLabels.trailingEdge(from: 300, avoiding: [230, 289]) == 230 - radius)
    }

    @Test("a name is never pushed out of the plot")
    func staysInside() {
        #expect(ZoneBandLabels.trailingEdge(from: 100, avoiding: [89, 60, 30]) == width)
    }
}
