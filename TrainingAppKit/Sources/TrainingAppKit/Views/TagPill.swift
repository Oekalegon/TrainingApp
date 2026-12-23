import SwiftUI

/// A tag as a pill, filled when it is on (IOS-120).
struct TagPill: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        if isOn {
            button.buttonStyle(.borderedProminent).accessibilityAddTraits(.isSelected)
        } else {
            button.buttonStyle(.bordered)
        }
    }

    private var button: some View {
        Button(action: action) {
            Text(title)
                .appFont(.subheadline.weight(.semibold))
                .lineLimit(1)
        }
        .buttonBorderShape(.capsule)
    }
}
