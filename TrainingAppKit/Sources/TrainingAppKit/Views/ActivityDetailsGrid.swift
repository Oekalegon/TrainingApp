import SwiftUI

/// The activity screen's details grid (IOS-118): every figure as a label over a value, in rows of three, or two at
/// large text sizes, under "Activity Details". The values take the colours the workout cards give them
/// (``WorkoutFigures``, IOS-101): time yellow, distance blue, ascent and median elevation brown, the load with its bolt; heart rate red and
/// pace blue, as the charts draw them; the relative effort light purple, its number in a circle, and the shoes light
/// brown. There is no separate row of headline figures; the order (see
/// ``ActivityDetailViewModel/figures(distanceSystem:)``) puts what belongs together side by side.
struct ActivityDetailsGrid: View {
    let figures: [ActivityDetailFigure]
    /// Said under the grid, such as where an estimated load comes from.
    var footnote: String?
    /// The pair of shoes the activity was done in (IOS-145), under the figures across the card: a name is too long
    /// for one of the grid's columns.
    var shoeName: String?
    /// The town and country a course starts in (APP-88), across the card as the shoes are.
    var location: String?
    /// The section's title: the planned workout's grid is "Expected" (IOS-166).
    var title: LocalizedStringKey = "Activity Details"

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 16) {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                    ForEach(figures) { figure in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(figure.label)
                                .appFont(.caption)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 3) {
                                if let symbol = Self.symbolName(figure) {
                                    Image(systemName: symbol)
                                        // The effort's circle holds a number, so it is as large as the text beside it.
                                        .appFont(figure.effort == nil ? .subheadline.weight(.semibold) : .title2)
                                }
                                if let effort = figure.effort {
                                    Text(RelativeEffort.word(effort))
                                } else {
                                    // The unit small after the value, as the cards' figures write it.
                                    ActivityFigure.textWithSmallUnit(figure.value)
                                }
                            }
                            .appFont(.title3.weight(.semibold))
                            // An estimate or forecast is grey, as the planned figures of the plan card are (IOS-166).
                            .foregroundStyle(figure.isEstimated ? Color.secondary : Self.color(figure.kind))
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
                if let location {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Location")
                            .appFont(.caption)
                            .foregroundStyle(.secondary)
                        Text(location)
                            .appFont(.title3.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
                if let shoeName {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Shoes")
                            .appFont(.caption)
                            .foregroundStyle(.secondary)
                        Text(shoeName)
                            .appFont(.subheadline.weight(.semibold))
                            .foregroundStyle(WorkoutColors.shoes)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.vertical, 6)
        } header: {
            Text(title)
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
        case .ascent, .medianElevation: WorkoutColors.elevation
        case .averageHeartRate, .maximumHeartRate: .red
        case .perceivedEffort: WorkoutColors.effort
        case .load: .primary
        }
    }

    /// The symbol before the value: the load's bolt, as on the cards, since it has no unit to name it, and the
    /// relative effort's number in a circle.
    static func symbolName(_ figure: ActivityDetailFigure) -> String? {
        if let effort = figure.effort { return "\(effort).circle.fill" }
        return figure.kind == .load ? TrainingMetricKind.load.icon : nil
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .topLeading), count: typeSize.isAccessibilitySize ? 2 : 3)
    }
}
