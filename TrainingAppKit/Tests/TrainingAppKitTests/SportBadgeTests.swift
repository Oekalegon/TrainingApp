import SwiftUI
import Testing
@testable import TrainingAppKit

@MainActor
@Suite("Sport badge (IOS-101)")
struct SportBadgeTests {
    @Test("a done workout's circle is filled with the intensity's colour")
    func done() {
        #expect(SportBadge.colors(for: .done, tint: .red) == .init(fill: .red, ring: nil, symbol: .black))
    }

    @Test("a planned workout's circle is open, its ring and symbol in the intensity's colour")
    func planned() {
        #expect(SportBadge.colors(for: .planned, tint: .green) == .init(fill: nil, ring: .green, symbol: .green))
    }

    @Test("without an intensity the badge is grey, still filled when done and open when planned")
    func unknownIntensity() {
        #expect(SportBadge.colors(for: .done, tint: nil).fill != nil)
        #expect(SportBadge.colors(for: .done, tint: nil).symbol == .white)
        #expect(SportBadge.colors(for: .planned, tint: nil) == .init(fill: nil, ring: .secondary, symbol: .primary))
    }

    @Test("a missed workout is grey whatever its intensity")
    func missed() {
        #expect(SportBadge.colors(for: .missed, tint: .red) == .init(fill: nil, ring: .secondary, symbol: .secondary))
    }
}
