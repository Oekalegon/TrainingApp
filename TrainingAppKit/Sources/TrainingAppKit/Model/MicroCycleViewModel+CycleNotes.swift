import Foundation
import TrainingCore

/// The notes of one of the cycles a period lies in (KIT-38), for the week view's notes sheet.
public struct CycleNoteEntry: Identifiable, Hashable, Sendable {
    /// The cycle's id.
    public let id: UUID
    public let level: CycleLevel
    /// The cycle's name, without the macro-cycle's in front of it.
    public let title: String
    /// Empty without notes.
    public var notes: String
}

extension MicroCycleViewModel {
    /// What the header of the period starting `periodStart` shows of the cycle notes: the micro-cycle's own, and whether
    /// it or a cycle around it has any. Lighter than ``cycleNoteEntries(for:)``, since it is read on the swipe path.
    public func cycleNotesSummary(for periodStart: Date) -> (micro: String?, hasNotes: Bool) {
        let index = planIndex()
        guard let micro = micro(containing: periodStart) else { return (nil, false) }
        var next: TrainingCycle? = micro
        var seen: Set<UUID> = []
        while let cycle = next, seen.insert(cycle.id).inserted {
            if cycle.notes != nil { return (micro.notes, true) }
            next = cycle.parentID.flatMap { index.byID[$0] }
        }
        return (nil, false)
    }

    /// The cycles around the period starting `periodStart` with their notes: the micro-cycle, then its meso- and
    /// macro-cycle. Empty when the period isn't a planned micro-cycle.
    public func cycleNoteEntries(for periodStart: Date) -> [CycleNoteEntry] {
        let index = planIndex()
        guard var cycle = micro(containing: periodStart) else { return [] }
        let all = Array(index.byID.values)
        var entries: [CycleNoteEntry] = []
        var seen: Set<UUID> = []
        while seen.insert(cycle.id).inserted {
            entries.append(CycleNoteEntry(
                id: cycle.id, level: cycle.level,
                title: CycleSchedule.displayName(of: cycle, in: all, calendar: calendar), notes: cycle.notes ?? ""
            ))
            guard let parent = cycle.parentID.flatMap({ index.byID[$0] }) else { break }
            cycle = parent
        }
        return entries
    }

    /// Saves the notes of the `entries` that differ from what is stored. Notes change no load and no schedule, so
    /// nothing else is refreshed.
    ///
    /// - Returns: `false` if a store failed.
    @discardableResult
    public func saveCycleNotes(_ entries: [CycleNoteEntry]) async -> Bool {
        do {
            for entry in entries {
                try await model.setNotes(entry.notes, forCycle: entry.id)
            }
        } catch {
            return false
        }
        // A cycle read ahead of the first load would otherwise keep its old notes.
        for entry in entries {
            if let index = peekedCycles.firstIndex(where: { $0.id == entry.id }) {
                peekedCycles[index].notes = TrainingCycle.normalizedNotes(entry.notes)
            }
        }
        return true
    }
}
