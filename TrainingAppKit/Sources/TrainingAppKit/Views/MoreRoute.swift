import Foundation

/// A screen the More tab can push (MVP2-123, IOS-112, design doc §2.3). The tab's `NavigationStack` path is owned by
/// `AppTabView`, so it can open a screen from elsewhere, as the week view's Watch permission banner does. It is a
/// `NavigationPath`, as the screens pushed hold routes of other types too (the Workout Library's levels).
enum MoreRoute: Hashable {
    case plans
    case workoutLibrary
    case shoes
    case courses
    /// The results of the performance tests over time (TRN-58).
    case testResults
    case personalInformation
    case heartRateZones
    case paceZones
    /// The threshold power per sport and power source (IOS-180).
    case powerZones
    /// The threshold power, the aerobic line and watts per metre a second over time (IOS-188), pushed from Personal Information.
    case powerProgress
    /// The grade-cost curve behind grade-adjusted pace and the athlete's own scales of it (IOS-189), pushed from Personal Information.
    case gradeCurve
    case appleHealth
    case appleWatch
    case mac
    case synchronisation
    case watchAlerts
    case watchScreens
    case calendar
    /// The new-workout notification's switch (IOS-174).
    case notifications
    case mapData
    case developer

    /// The path to the Apple Watch synchronisation settings, where the permission lives: what the
    /// week view's Watch permission banner opens (MVP2-117).
    static let watchSettings: [MoreRoute] = [.appleWatch, .synchronisation]

    /// The screen's navigation title, also its row title in the list that opens it.
    var title: String {
        switch self {
        case .plans: "Plans"
        case .workoutLibrary: "Workout Library"
        case .shoes: "Shoes"
        case .courses: "Courses"
        case .testResults: "Test Results"
        case .personalInformation: "Personal Information"
        case .heartRateZones: "Heart Rate Zones"
        case .paceZones: "Pace Zones"
        case .powerZones: "Power Zones"
        case .powerProgress: "Power Progress"
        case .gradeCurve: "Grade Curve"
        case .appleHealth: "Apple Health"
        case .appleWatch: "Apple Watch"
        case .mac: "Mac"
        case .synchronisation: "Synchronisation"
        case .watchAlerts: "Alerts During a Run"
        case .watchScreens: "Run Screens"
        case .calendar: "Calendar"
        case .notifications: "Notifications"
        case .mapData: "Map Data"
        case .developer: "Developer"
        }
    }

    /// The row's SF Symbol.
    var systemImage: String {
        switch self {
        case .plans: "list.bullet.rectangle"
        case .workoutLibrary: "books.vertical"
        case .shoes: "shoe.2"
        case .courses: "point.topleft.down.to.point.bottomright.curvepath"
        case .testResults: "stopwatch"
        case .personalInformation: "person.crop.circle"
        case .heartRateZones: "heart.fill"
        case .paceZones: "figure.run"
        case .powerZones: "bolt.fill"
        case .powerProgress: "chart.line.uptrend.xyaxis"
        case .gradeCurve: "mountain.2"
        case .appleHealth: "heart.text.square"
        case .appleWatch: "applewatch"
        case .mac: "desktopcomputer"
        case .synchronisation: "arrow.triangle.2.circlepath"
        case .watchAlerts: "speaker.wave.2"
        case .watchScreens: "rectangle.stack"
        case .calendar: "calendar"
        case .notifications: "bell.badge"
        case .mapData: "map"
        case .developer: "wrench.and.screwdriver"
        }
    }
}
