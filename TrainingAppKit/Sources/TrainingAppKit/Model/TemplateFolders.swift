import Foundation
import TrainingCore

/// The athlete's folders for the built-in workout templates (MVP2-162), which are constants and can't carry a folder of their
/// own (``TrainingCore/WorkoutTemplate/folder``). Kept on the device, like the watch screen links of the built-in templates
/// (``WatchScreenLinks``): a built-in template filed on the iPhone is not filed on the Mac.
public struct TemplateFolders: @unchecked Sendable {
    private let defaults: UserDefaults
    private static let key = "templateFolders.v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private var folders: [String: String] {
        get { defaults.dictionary(forKey: Self.key) as? [String: String] ?? [:] }
        nonmutating set { defaults.set(newValue, forKey: Self.key) }
    }

    /// The folder of a built-in template, or `nil` for none.
    public func folder(forTemplate id: UUID) -> String? {
        folders[id.uuidString]
    }

    /// Files a built-in template in `folder`, or takes it out with `nil` (or a blank name).
    public func set(_ folder: String?, forTemplate id: UUID) {
        var folders = folders
        folders[id.uuidString] = WorkoutTemplate.folderName(folder)
        self.folders = folders
    }
}

