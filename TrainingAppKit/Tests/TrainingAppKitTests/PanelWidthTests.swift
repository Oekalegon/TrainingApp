#if os(macOS)
import Testing
@testable import TrainingAppKit

struct PanelWidthTests {
    @Test("A panel's width stays within its limits and the room there is")
    func clamping() {
        #expect(PanelWidth.clamped(300, to: 190...460) == 300)
        #expect(PanelWidth.clamped(100, to: 190...460) == 190)
        #expect(PanelWidth.clamped(600, to: 190...460) == 460)
        #expect(PanelWidth.clamped(400, to: 190...460, available: 320) == 320)
        // Too little room: the panel keeps its smallest width.
        #expect(PanelWidth.clamped(400, to: 190...460, available: 100) == 190)
    }
}
#endif
