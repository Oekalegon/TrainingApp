import SwiftUI

/// The colours of a workout's figures on the redesign's cards (IOS-101): the same for an activity and a planned
/// workout. The words and units beside them say what each is, so colour is never the only sign. The colours of the
/// intensity profile are ``WorkoutIntensityLevel/color``.
enum WorkoutColors {
    static let duration = Color.yellow
    /// A lighter blue than the system's, which is too dim for figures on a dark card.
    static let distance = Color(red: 100 / 255, green: 181 / 255, blue: 255 / 255)
    /// A dark green, apart from the brighter green of low intensity, yet readable on a dark card.
    static let climb = Color(red: 52 / 255, green: 148 / 255, blue: 84 / 255)
}
