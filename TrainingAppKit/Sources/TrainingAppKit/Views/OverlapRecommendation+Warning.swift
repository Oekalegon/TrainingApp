import TrainingCore

/// VoiceOver/tooltip text for the overlap-warning badge of a done ``WorkoutCard`` (MVP1-63) — mirrors what
/// `ActivityOverlapChecker`'s own doc comments say to do about each case, condensed to a phrase
/// short enough to read as one badge's label rather than a full sentence.
extension OverlapRecommendation {
    var warningLabel: String {
        switch self {
        case .duplicate: "Possible duplicate activity"
        case .merge: "Overlaps another activity with different data"
        case .conflict: "Overlaps another activity"
        case .join: "May be one session split in two"
        case .possibleMultisport: "Close to another activity"
        }
    }
}
