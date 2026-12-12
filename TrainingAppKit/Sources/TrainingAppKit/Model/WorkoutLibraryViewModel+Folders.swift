import Foundation
import TrainingCore

/// The levels of the library (MVP2-162): sport ▸ kind ▸ the athlete's folders ▸ templates, and filing templates in folders.
extension WorkoutLibraryViewModel {
    /// The templates of one kind of one sport: the athlete's folders by name, then the templates in none, by name.
    public struct KindSection: Identifiable, Equatable, Sendable, Hashable {
        public let sport: Sport
        public let kind: WorkoutKind
        /// The folders, by name.
        public let folders: [FolderGroup]
        /// The templates in no folder, by name.
        public let entries: [Entry]

        public var id: String { "\(sport)/\(kind.rawValue)" }
        /// How many templates the kind has, in folders or not.
        public var count: Int { entries.count + folders.reduce(0) { $0 + $1.entries.count } }

        /// The kinds of `entries` of one sport, in ``WorkoutKind``'s order; kinds without templates are left out.
        static func kinds(of entries: [Entry], sport: Sport) -> [KindSection] {
            Dictionary(grouping: entries, by: \.kind).sorted { $0.key < $1.key }.map { kind, entries in
                let filed = Dictionary(grouping: entries.filter { $0.folder != nil }, by: { $0.folder! })
                return KindSection(
                    sport: sport, kind: kind,
                    folders: filed.keys.sorted(by: byName).map { FolderGroup(name: $0, entries: sortedByName(filed[$0]!)) },
                    entries: sortedByName(entries.filter { $0.folder == nil }))
            }
        }

        public static func == (lhs: KindSection, rhs: KindSection) -> Bool {
            lhs.sport == rhs.sport && lhs.kind == rhs.kind && lhs.folders == rhs.folders && lhs.entries == rhs.entries
        }

        public func hash(into hasher: inout Hasher) { hasher.combine(id) }
    }

    /// One of the athlete's folders inside a kind, with its templates by name.
    public struct FolderGroup: Identifiable, Equatable, Sendable {
        public let name: String
        public let entries: [Entry]

        public var id: String { name }
    }

    /// The kind section of `sport` and `kind`, for a screen that shows one; `nil` when it has no templates (any more).
    public func kindSection(sport: Sport, kind: WorkoutKind, asOf today: Date = .now) -> KindSection? {
        sections(asOf: today).first { $0.sport == sport }?.kinds.first { $0.kind == kind }
    }

    /// The names of the folders in a kind of a sport, by name, for choosing one to file a template in.
    public func folderNames(sport: Sport, kind: WorkoutKind) -> [String] {
        _ = foldersVersion
        let custom = Set(model.activeTemplates.map(\.id))
        let names = templates.filter { $0.sport == sport && $0.kind == kind }.compactMap { template in
            custom.contains(template.id) ? template.folder : builtInFolders.folder(forTemplate: template.id)
        }
        return Set(names).sorted(by: Self.byName)
    }

    /// Files a template in `folder`, or takes it out of its folder with `nil`: one of the athlete's own is saved with it (and so
    /// syncs), a built-in one is filed on this device (``TemplateFolders``).
    ///
    /// - Returns: Whether it worked; a failure to save sets ``actionError``.
    @discardableResult
    public func setFolder(_ folder: String?, forTemplate id: UUID) async -> Bool {
        if var template = model.activeTemplates.first(where: { $0.id == id }) {
            template.folder = folder
            do {
                try await model.add(template)
                return true
            } catch {
                actionError = "Couldn't move this workout template: \(error.localizedDescription)"
                return false
            }
        }
        guard builtInTemplates.contains(where: { $0.id == id }) else { return false }
        builtInFolders.set(folder, forTemplate: id)
        foldersVersion += 1
        return true
    }

    /// Renames a folder of a kind of a sport, on every template in it. A blank name takes them all out of the folder; the
    /// name of another folder there puts them in it.
    ///
    /// - Returns: Whether every template was moved; a failure to save one sets ``actionError`` and leaves the rest as they are.
    @discardableResult
    public func renameFolder(_ name: String, to newName: String, sport: Sport, kind: WorkoutKind) async -> Bool {
        guard let section = kindSection(sport: sport, kind: kind), let folder = section.folders.first(where: { $0.name == name })
        else { return false }
        let target = WorkoutTemplate.folderName(newName)
        for entry in folder.entries {
            guard await setFolder(target, forTemplate: entry.id) else { return false }
        }
        return true
    }

    nonisolated static func byName(_ a: String, _ b: String) -> Bool {
        a.localizedStandardCompare(b) == .orderedAscending
    }

    nonisolated static func sortedByName(_ entries: [Entry]) -> [Entry] {
        entries.sorted { byName($0.template.name, $1.template.name) }
    }
}

extension WorkoutKind {
    /// The kind's name in the libraries and pickers (MVP2-162).
    public var displayName: String {
        switch self {
        case .easy: "Easy & Recovery"
        case .long: "Long Workouts"
        case .tempo: "Tempo"
        case .interval: "Intervals"
        case .hills: "Hills"
        case .test: "Tests"
        case .race: "Races"
        case .other: "Other"
        }
    }

    /// The kind's symbol in the libraries.
    public var symbolName: String {
        switch self {
        case .easy: "leaf"
        case .long: "road.lanes"
        case .tempo: "speedometer"
        case .interval: "repeat"
        case .hills: "mountain.2"
        case .test: "heart.text.square"
        case .race: "flag.checkered"
        case .other: "square.grid.2x2"
        }
    }
}
