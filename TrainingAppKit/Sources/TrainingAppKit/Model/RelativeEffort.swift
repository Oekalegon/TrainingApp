/// How hard an activity felt, on the athlete's 1...10 scale (IOS-119), in words.
enum RelativeEffort {
    static let range = 1...10

    /// "Easy" for 1 to 3, "Moderate" for 4 to 6 and "Hard" from 7.
    static func word(_ effort: Int) -> String {
        switch effort {
        case ...3: "Easy"
        case 4...6: "Moderate"
        default: "Hard"
        }
    }

    /// "Hard 8", as the details grid writes it.
    static func text(_ effort: Int) -> String { "\(word(effort)) \(effort)" }
}
