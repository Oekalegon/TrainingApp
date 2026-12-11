import Foundation
import TrainingCore

/// What the shoe editor holds while a pair is added or changed (IOS-145).
public struct ShoeDraft: Identifiable, Hashable {
    public let id: UUID
    public var name: String
    public var brand: String
    public var model: String
    public var version: String
    /// The distance already on the pair, as typed, in the unit of ``system``; empty for none.
    public var startingDistance: String
    /// The kinds of workout the pair is the default for.
    public var defaultKinds: Set<ShoeKind>
    public let isNew: Bool
    let system: DistanceSystem
    /// The pair being changed, kept for what the editor doesn't offer: when it was added and retired.
    private let original: Shoe?
    /// The distance as the editor opened, so that saving without touching it keeps the exact meters.
    private let openedDistance: String

    /// A draft of `shoe`, or of a new pair when `nil`.
    public init(_ shoe: Shoe? = nil, system: DistanceSystem = .deviceDefault) {
        id = shoe?.id ?? UUID()
        name = shoe?.name ?? ""
        brand = shoe?.brand ?? ""
        model = shoe?.model ?? ""
        version = shoe?.version ?? ""
        let units = (shoe?.startingDistanceMeters ?? 0) / RaceGoalText.metersPerUnit(system)
        startingDistance = units > 0 ? RaceGoalText.text(of: units) : ""
        openedDistance = startingDistance
        defaultKinds = shoe?.defaultKinds ?? []
        isNew = shoe == nil
        original = shoe
        self.system = system
    }

    /// The unit ``startingDistance`` is typed in.
    var unit: String { RaceGoalText.distanceUnit(system) }

    private var startingMeters: Double? {
        if let original, startingDistance == openedDistance { return original.startingDistanceMeters }
        if startingDistance.trimmingCharacters(in: .whitespaces).isEmpty { return 0 }
        return RaceGoalText.number(startingDistance).map { $0 * RaceGoalText.metersPerUnit(system) }
    }

    /// Whether the pair has something to be called by and a distance that can be read.
    var isValid: Bool {
        [name, brand, model].contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } && startingMeters != nil
    }

    /// The pair to save, or `nil` while the draft isn't valid. `asOf` stamps a new pair.
    public func build(asOf today: Date = .now) -> Shoe? {
        guard isValid, let startingMeters else { return nil }
        return Shoe(
            id: id, name: name, brand: brand, model: model, version: version,
            startingDistanceMeters: startingMeters, addedDate: original?.addedDate ?? today,
            retiredDate: original?.retiredDate, defaultKinds: defaultKinds)
    }
}
