import Foundation
import TrainingCore

extension Race {
    /// Whole days from `today` to the race's day; 0 on the day itself.
    func daysToGo(asOf today: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: today), to: calendar.startOfDay(for: date)).day ?? 0
    }

    /// "Today", "Tomorrow" or "In 36 days".
    func daysToGoText(asOf today: Date, calendar: Calendar) -> String {
        switch daysToGo(asOf: today, calendar: calendar) {
        case 0: "Today"
        case 1: "Tomorrow"
        case let days: "In \(days) days"
        }
    }
}
