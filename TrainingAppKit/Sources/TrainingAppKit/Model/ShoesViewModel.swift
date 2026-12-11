import Foundation
import Observation
import TrainingCore

/// The Shoes screen under More (IOS-145): the athlete's pairs with the distance run in each.
@Observable @MainActor
public final class ShoesViewModel {
    private let model: TrainingModel
    private let system: DistanceSystem
    /// The distance in each pair, in meters; read by ``reload()``.
    public private(set) var distances: [UUID: Double] = [:]
    /// What went wrong with the last read or change, for an alert.
    public var errorMessage: String?

    public init(model: TrainingModel, system: DistanceSystem = .deviceDefault) {
        self.model = model
        self.system = system
    }

    /// The pairs in use.
    public var inUse: [Shoe] { model.shoes.filter { !$0.isRetired } }
    /// The retired pairs.
    public var retired: [Shoe] { model.shoes.filter(\.isRetired) }

    /// Reads the distances again.
    public func reload() async {
        do {
            distances = try await model.shoeDistances()
        } catch {
            errorMessage = "Couldn't read the distances: \(error.localizedDescription)"
        }
    }

    /// "412 km", or nothing before the first read.
    public func distanceText(_ shoe: Shoe) -> String {
        guard let meters = distances[shoe.id] else { return "" }
        let units = meters / RaceGoalText.metersPerUnit(system)
        return "\(units.formatted(.number.precision(.fractionLength(0)))) \(RaceGoalText.distanceUnit(system))"
    }

    /// "Road, Trail", or `nil` for a pair that is no kind's default.
    public func defaultsText(_ shoe: Shoe) -> String? {
        let names = ShoeKind.allCases.filter(shoe.defaultKinds.contains).map(\.displayName)
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }

    /// The brands to offer for a pair.
    public var brands: [String] { ShoeCatalog.brands(own: model.shoes) }

    /// The models to offer for a pair of `brand`.
    public func models(of brand: String) -> [String] {
        ShoeCatalog.models(of: brand, own: model.shoes)
    }

    public func draft(_ shoe: Shoe? = nil) -> ShoeDraft {
        ShoeDraft(shoe, system: system)
    }

    /// Saves the draft; `false`, with ``errorMessage`` set, when the store fails.
    public func save(_ draft: ShoeDraft) async -> Bool {
        guard let shoe = draft.build() else { return false }
        return await change { try await self.model.save(shoe) }
    }

    /// Puts a retired pair back in use.
    public func bringBack(_ shoe: Shoe) async -> Bool {
        var shoe = shoe
        shoe.retiredDate = nil
        return await change { try await self.model.save(shoe) }
    }

    public func retire(_ shoe: Shoe, asOf today: Date = .now) async -> Bool {
        var shoe = shoe
        shoe.retiredDate = today
        return await change { try await self.model.save(shoe) }
    }

    /// Deletes a pair never worn, and retires one that was.
    public func delete(_ shoe: Shoe) async -> Bool {
        await change { try await self.model.removeShoe(id: shoe.id) }
    }

    private func change(_ operation: () async throws -> Void) async -> Bool {
        do {
            try await operation()
        } catch {
            errorMessage = "Couldn't save your shoes: \(error.localizedDescription)"
            return false
        }
        await reload()
        return true
    }
}
