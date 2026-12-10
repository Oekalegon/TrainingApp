import TrainingCore

extension ActivityTag {
    /// The tag as the app shows it (IOS-120): a name for each built-in tag, the athlete's own words otherwise.
    var displayName: String {
        switch self {
        case .race: "Race"
        case .longRun: "Long Run"
        case .workout: "Workout"
        case .recovery: "Recovery"
        default: name
        }
    }
}
