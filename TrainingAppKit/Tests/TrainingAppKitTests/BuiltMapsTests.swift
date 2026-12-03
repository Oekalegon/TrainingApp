import Foundation
import Testing
@testable import TrainingAppKit

@Suite("What phone-built maps left behind (MVP4-105)")
struct BuiltMapsTests {
    @Test("the downloaded region files go and the built maps stay")
    func leftovers() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("built-maps-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        for folder in ["Sources", "Built/Utrecht"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
            try Data("x".utf8).write(to: root.appendingPathComponent(folder).appendingPathComponent("file"))
        }
        BuiltMaps.removeLeftoverDownloads(in: root)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("Sources").path))
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("Built/Utrecht/file").path))
        // Nothing to remove is fine.
        BuiltMaps.removeLeftoverDownloads(in: root)
    }
}
