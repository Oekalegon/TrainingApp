import SwiftUI

/// The weather figures under the activity screen's date (IOS-137): the temperature and the humidity side by side, each
/// with its symbol before the value and a small label under the value.
struct ActivityWeatherView: View {
    let weather: ActivityWeatherLine

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if weather.wind != nil {
                // A forecast's three figures stay on one line (asked for 2026-12-13), in smaller type where they don't fit.
                ViewThatFits(in: .horizontal) {
                    row(spacing: 24, valueFont: .title3.weight(.semibold))
                    row(spacing: 16, valueFont: .headline)
                    row(spacing: 12, valueFont: .subheadline.weight(.semibold))
                    // At the largest text sizes: shrunk to fit rather than wrapped.
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        figures(valueFont: .subheadline.weight(.semibold))
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                }
            } else {
                // One under the other where they don't fit side by side, as at the accessibility text sizes.
                ActivityFigures { figures(valueFont: .title3.weight(.semibold)) }
            }
            if let caption = weather.caption {
                Text(caption)
                    .appFont(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func row(spacing: CGFloat, valueFont: Font) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: spacing) {
            figures(valueFont: valueFont).fixedSize()
        }
    }

    @ViewBuilder private func figures(valueFont: Font) -> some View {
        if let figure = weather.weather {
            // The condition in its own colours: a yellow sun, a white cloud, blue rain.
            self.figure(figure, valueFont: valueFont) { $0.symbolRenderingMode(.multicolor) }
        }
        if let figure = weather.humidity {
            self.figure(figure, valueFont: valueFont) { $0.foregroundStyle(.cyan) }
        }
        if let figure = weather.wind {
            self.figure(figure, valueFont: valueFont) {
                $0.foregroundStyle(.secondary).rotationEffect(.degrees(figure.symbolRotation ?? 0))
            }
        }
    }

    /// The symbol on the value's line, and the label under the value.
    private func figure(
        _ figure: ActivityWeatherLine.Figure, valueFont: Font, symbol: (Image) -> some View
    ) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 0) {
            GridRow {
                symbol(Image(systemName: figure.symbolName))
                    .appFont(valueFont)
                    .gridColumnAlignment(.center)
                Text(figure.value)
                    .appFont(valueFont)
                    .foregroundStyle(.primary)
            }
            GridRow {
                Color.clear
                    .gridCellUnsizedAxes([.horizontal, .vertical])
                Text(figure.label)
                    .appFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(figure.accessibilityLabel)
    }
}
