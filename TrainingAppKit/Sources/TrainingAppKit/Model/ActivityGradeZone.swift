import Foundation

/// How steep ground is for a runner (IOS-130). Climbs and descents have bounds of their own, since a climb is limited
/// by the heart and lungs and a descent by the braking on the legs, which sets in later.
public enum ActivityGradeZone: Int, CaseIterable, Sendable {
    case extremeDescent = -4, verySteepDescent, steepDescent, moderateDescent
    case gentle = 0, moderateClimb, steepClimb, verySteepClimb, extremeClimb

    /// The grades, as fractions, at which a climb becomes moderate, steep, very steep and extreme.
    static let climbBounds = [0.03, 0.06, 0.10, 0.15]
    /// The same going down.
    static let descentBounds = [0.05, 0.10, 0.15, 0.20]

    /// The zone of `grade`, a fraction (0.05 is 5 %); a grade on a bound is in the steeper zone.
    init(grade: Double) {
        // A hair of room, so that a grade worked out as 0.0599999 counts as 6 %.
        let reached = (grade < 0 ? Self.descentBounds : Self.climbBounds).filter { abs(grade) >= $0 - 1e-9 }.count
        self = Self(rawValue: grade < 0 ? -reached : reached) ?? .gentle
    }

    var name: String {
        switch self {
        case .gentle: "Gentle"
        case .moderateClimb: "Moderate Climb"
        case .steepClimb: "Steep Climb"
        case .verySteepClimb: "Very Steep Climb"
        case .extremeClimb: "Extreme Climb"
        case .moderateDescent: "Moderate Descent"
        case .steepDescent: "Steep Descent"
        case .verySteepDescent: "Very Steep Descent"
        case .extremeDescent: "Extreme Descent"
        }
    }

    /// "3–6 %", "> 15 %" or "−10 to −15 %"; gentle runs from the first descent bound to the first climb bound.
    var rangeText: String {
        let bounds = (rawValue < 0 ? Self.descentBounds : Self.climbBounds).map { Int(($0 * 100).rounded()) }
        let step = abs(rawValue)
        if self == .gentle { return "−\(Int((Self.descentBounds[0] * 100).rounded())) to \(bounds[0]) %" }
        let sign = rawValue < 0 ? "−" : ""
        if step == bounds.count { return "> \(sign)\(bounds[step - 1]) %" }
        return rawValue < 0 ? "−\(bounds[step - 1]) to −\(bounds[step]) %" : "\(bounds[step - 1])–\(bounds[step]) %"
    }
}

/// What was run in one grade zone.
public struct ActivityGradeZoneTotal: Equatable, Sendable, Identifiable {
    public let zone: ActivityGradeZone
    public let meters: Double
    /// Seconds, without pauses.
    public let seconds: TimeInterval

    public var id: Int { zone.rawValue }
}
