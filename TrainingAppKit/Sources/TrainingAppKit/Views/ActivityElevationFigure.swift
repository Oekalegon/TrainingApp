import SwiftUI
import TrainingCore

/// A labelled elevation figure.
struct ActivityElevationFigure: View {
    let label: String
    let meters: Double?
    let system: DistanceSystem
    var font: Font = .title3

    var body: some View {
        ActivityFigure(
            label: label, value: meters.map { ActivityDetailViewModel.heightText($0, in: system) } ?? "–", font: font)
    }
}
