import SwiftUI

/// A view whose body is `content`, so that what `content` reads from an observable model is tracked and a change
/// rebuilds it. For a destination written inline, which otherwise keeps showing what it was pushed with.
struct ObservedContent<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View { content() }
}
