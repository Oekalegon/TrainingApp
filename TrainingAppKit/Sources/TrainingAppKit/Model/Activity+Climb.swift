import TrainingCore

extension Activity {
    /// The meters climbed when that is worth showing on a card (IOS-101): more than 50 m. Less, and a flat route's
    /// small ups and downs would stand beside every distance.
    var significantClimbMeters: Double? {
        guard let gain = elevation?.gainMeters, gain > 50 else { return nil }
        return gain
    }
}
