import Foundation
import TrainingCore

extension TrainingModel {
    /// The athlete's own tags, on their activities and workout templates (IOS-148), alphabetically: what the tag
    /// pickers offer beside the built-in tags. Activities are read from the store, over all dates.
    func ownTags() async -> [ActivityTag] {
        let everything = Date.distantPast...Date.distantFuture
        let items = (try? await stores.activityStore.activityListItems(in: everything)) ?? []
        let used = items.flatMap { $0.tags ?? [] } + templates.flatMap { $0.tags ?? [] }
        return Set(used.filter { !$0.isBuiltIn })
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
