import SwiftUI

/// The activity screen's details grid (IOS-118): every figure as a label over a value, in rows of three, or two at
/// large text sizes. There is no separate row of headline figures; time, distance, load and average heart rate come
/// first in the grid (see ``ActivityDetailViewModel/figures(distanceSystem:)``).
struct ActivityDetailsGrid: View {
    let figures: [ActivityDetailFigure]
    /// Said under the grid, such as where an estimated load comes from.
    var footnote: String?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Section {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                ForEach(figures) { figure in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(figure.label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(figure.value)
                            .font(.title3.weight(.semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(figure.label)
                    .accessibilityValue(EstimateMarker.spoken(figure.value, isEstimated: figure.isEstimated))
                }
            }
            .padding(.vertical, 6)
        } footer: {
            if let footnote {
                Text(footnote)
            }
        }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .topLeading), count: typeSize.isAccessibilitySize ? 2 : 3)
    }
}
