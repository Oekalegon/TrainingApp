import SwiftUI
import Testing
@testable import TrainingAppKit

@MainActor
struct TextScaleTests {
    /// A unit is a text inside a text: a styled view there would be written out as its description.
    @Test func aFigureWithASmallUnitStaysText() {
        let description = String(describing: ActivityFigure.textWithSmallUnit("5:50 /km"))
        #expect(!description.contains("AppFont"))
        #expect(!description.contains("ModifiedContent"))
    }
}
