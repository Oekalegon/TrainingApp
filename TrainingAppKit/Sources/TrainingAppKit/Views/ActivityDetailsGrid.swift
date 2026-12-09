import SwiftUI

/// The activity screen's details grid (IOS-118): every figure as a label over a value, in rows of three, or two at
/// large text sizes, under "Activity Details". The values take the colours the workout cards give them (``WorkoutFigures``, IOS-101): time
/// yellow, distance blue, climb green, the load with its bolt; heart rate red and pace blue, as the charts draw them. There is no separate row of headline figures; the order (see
/// ``ActivityDetailViewModel/figures(distanceSystem:)``) puts what belongs together side by side.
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
                        HStack(spacing: 3) {
                            if let symbol = Self.symbolName(figure.kind) {
                                Image(systemName: symbol)
                                    .font(.subheadline.weight(.semibold))
                            }
                            Text(figure.value)
                        }
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Self.color(figure.kind))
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
        } header: {
            Text("Activity Details")
        } footer: {
            if let footnote {
                Text(footnote)
            }
        }
    }

    /// The value's colour, as the cards and charts give it; the figures they don't show stay in the text colour.
    static func color(_ kind: ActivityDetailFigure.Kind) -> Color {
        switch kind {
        case .time, .elapsedTime: WorkoutColors.duration
        case .distance, .pace, .speed: WorkoutColors.distance
        case .climb: WorkoutColors.climb
        case .averageHeartRate, .maximumHeartRate: .red
        case .load, .cadence, .perceivedEffort: .primary
        }
    }

    /// The symbol before the value: the load's bolt, as on the cards, since it has no unit to name it.
    static func symbolName(_ kind: ActivityDetailFigure.Kind) -> String? {
        kind == .load ? TrainingMetricKind.load.icon : nil
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .topLeading), count: typeSize.isAccessibilitySize ? 2 : 3)
    }
}
