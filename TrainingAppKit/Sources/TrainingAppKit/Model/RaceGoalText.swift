import Foundation
import TrainingCore

/// Reading and writing the numbers typed into the Mac's race and goal inspectors (MAC-105).
enum RaceGoalText {
    static func metersPerUnit(_ system: DistanceSystem) -> Double {
        system == .metric ? 1000 : 1609.344
    }

    static func distanceUnit(_ system: DistanceSystem) -> String {
        system == .metric ? "km" : "mi"
    }

    /// A positive number typed with a point or a comma; `nil` for anything else.
    static func number(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard trimmed.wholeMatch(of: /[0-9]*\.?[0-9]+|[0-9]+\./) != nil, let number = Double(trimmed), number.isFinite
        else { return nil }
        return number
    }

    /// "5", "21.0975": as many decimals as the number needs, up to three.
    static func text(of number: Double) -> String {
        number.formatted(.number.grouping(.never).precision(.fractionLength(0...3)).locale(Locale(identifier: "en_US_POSIX")))
    }

    /// Seconds from "20" (minutes), "19:30" or "3:05:00"; `nil` for anything else, and for no time at all.
    static func seconds(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.count <= 5, part.allSatisfy(\.isASCII), part.allSatisfy(\.isNumber),
                  let number = Int(part) else { return nil }
            numbers.append(number)
        }
        // Only the first part may run past 59.
        guard numbers.dropFirst().allSatisfy({ $0 < 60 }) else { return nil }
        let seconds = switch numbers.count {
        case 1: numbers[0] * 60
        case 2: numbers[0] * 60 + numbers[1]
        default: numbers[0] * 3600 + numbers[1] * 60 + numbers[2]
        }
        return seconds > 0 ? Double(seconds) : nil
    }

    /// "19:30" or "3:05:00".
    static func time(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
        func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        return hours > 0 ? "\(hours):\(two(minutes)):\(two(rest))" : "\(minutes):\(two(rest))"
    }
}
