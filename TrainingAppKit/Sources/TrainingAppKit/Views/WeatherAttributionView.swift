import SwiftUI

/// The "Apple Weather" mark and a link to the page naming the forecast's sources (IOS-169), which Apple asks for
/// wherever its forecast is shown.
struct WeatherAttributionView: View {
    let attribution: WeatherAttribution
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: colorScheme == .dark ? attribution.darkMarkURL : attribution.lightMarkURL) { image in
                image.resizable().scaledToFit()
            } placeholder: {
                Text("Apple Weather").appFont(.caption)
            }
            .frame(height: 14)
            .accessibilityLabel("Apple Weather")
            Spacer(minLength: 0)
            Link("Data Sources", destination: attribution.legalPageURL)
                .appFont(.caption)
        }
    }
}
