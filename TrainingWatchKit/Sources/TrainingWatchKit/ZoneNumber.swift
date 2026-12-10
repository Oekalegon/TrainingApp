import Foundation

/// A zone position with its one decimal, as the screens write it: with the locale's decimal separator, as the iPhone
/// does. The spoken announcements don't use it: their voice is English.
enum ZoneNumber {
    static func text(_ value: Double, locale: Locale) -> String {
        value.formatted(.number.precision(.fractionLength(1)).grouping(.never).locale(locale))
    }
}
