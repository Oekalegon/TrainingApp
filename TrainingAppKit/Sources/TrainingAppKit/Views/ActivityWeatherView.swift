import SwiftUI

/// The weather figures under the activity screen's date (IOS-137): the temperature and the humidity side by side, each
/// with its symbol before the value and a small label under the value.
struct ActivityWeatherView: View {
    let weather: ActivityWeatherLine

    var body: some View {
        // One under the other where they don't fit side by side, as at the accessibility text sizes.
        ActivityFigures {
            if let figure = weather.weather {
                // The condition in its own colours: a yellow sun, a white cloud, blue rain.
                self.figure(figure) { $0.symbolRenderingMode(.multicolor) }
            }
            if let figure = weather.humidity {
                self.figure(figure) { $0.foregroundStyle(.cyan) }
            }
        }
    }

    /// The symbol on the value's line, and the label under the value.
    private func figure(_ figure: ActivityWeatherLine.Figure, symbol: (Image) -> some View) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 0) {
            GridRow {
                symbol(Image(systemName: figure.symbolName))
                    .font(.title3)
                    .gridColumnAlignment(.center)
                Text(figure.value)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            GridRow {
                Color.clear
                    .gridCellUnsizedAxes([.horizontal, .vertical])
                Text(figure.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(figure.accessibilityLabel)
    }
}
