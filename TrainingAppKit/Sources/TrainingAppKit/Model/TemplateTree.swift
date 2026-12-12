import Foundation
import TrainingCore

/// Templates by sport ▸ kind ▸ folder (MVP2-162), for the pickers: the planned-workout sheet's template menu. The library
/// works out the same levels from its entries (``WorkoutLibraryViewModel/KindSection``); this does it from bare templates.
struct TemplateTree: Equatable {
    struct SportGroup: Equatable, Identifiable {
        let sport: Sport
        let kinds: [KindGroup]
        var id: Sport { sport }
    }

    struct KindGroup: Equatable, Identifiable {
        let kind: WorkoutKind
        /// The folders by name, each with its templates by name.
        let folders: [(name: String, templates: [WorkoutTemplate])]
        /// The templates in no folder, by name.
        let templates: [WorkoutTemplate]
        var id: WorkoutKind { kind }

        static func == (lhs: KindGroup, rhs: KindGroup) -> Bool {
            lhs.kind == rhs.kind && lhs.templates == rhs.templates && lhs.folders.map(\.name) == rhs.folders.map(\.name)
                && lhs.folders.map(\.templates) == rhs.folders.map(\.templates)
        }
    }

    let sports: [SportGroup]

    /// The tree of `templates`, sports in the order they first appear.
    ///
    /// - Parameters:
    ///   - templates: The templates to offer.
    ///   - builtInFolders: The folders of the built-in templates, which carry none of their own.
    init(_ templates: [WorkoutTemplate], builtInFolders: TemplateFolders = TemplateFolders()) {
        let builtIn = Set(BuiltInWorkoutTemplates.all.map(\.id))
        func folder(_ template: WorkoutTemplate) -> String? {
            builtIn.contains(template.id) ? builtInFolders.folder(forTemplate: template.id) : template.folder
        }
        func byName(_ list: [WorkoutTemplate]) -> [WorkoutTemplate] {
            list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        var order: [Sport] = []
        for template in templates where !order.contains(template.sport) { order.append(template.sport) }
        sports = order.map { sport in
            let ofSport = templates.filter { $0.sport == sport }
            let kinds = Dictionary(grouping: ofSport, by: \.kind).sorted { $0.key < $1.key }.map { kind, list in
                let filed = Dictionary(grouping: list.filter { folder($0) != nil }, by: { folder($0)! })
                return KindGroup(
                    kind: kind,
                    folders: filed.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { ($0, byName(filed[$0]!)) },
                    templates: byName(list.filter { folder($0) == nil }))
            }
            return SportGroup(sport: sport, kinds: kinds)
        }
    }
}
