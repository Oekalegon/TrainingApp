#if os(macOS)
import SwiftUI

/// The Mac planning app's main window (MAC-100): the calendar once the stores are open.
public struct PlanningWindowView: View {
    private let session: PlanningSession

    public init(session: PlanningSession) {
        self.session = session
    }

    public var body: some View {
        // A stack, not a safe area inset: the calendar's split views draw under one (KIT-20).
        VStack(spacing: 0) {
            // Claude's draft waiting for approval.
            DraftBanner(session: session)
            PlanningSessionContent(session: session) {
                // A new view model (the iPhone's profile arrived) starts the calendar afresh.
                MonthCalendarView(viewModel: $0, download: session.download, link: session.link, maps: session.maps, heights: session.heightsProgress)
                    .id(ObjectIdentifier($0))
            }
        }
        // The inspector's route maps (MVP4-107, part b).
        .environment(\.activityRouteSource, session.routeSource)
        .frame(minWidth: 760, minHeight: 600)
        .modifier(TextScaled())
    }
}

/// Opens the session and shows `content` on its calendar, with the waiting and failed states.
struct PlanningSessionContent<Content: View>: View {
    let session: PlanningSession
    @ViewBuilder let content: (MonthCalendarViewModel) -> Content

    var body: some View {
        Group {
            switch session.state {
            case .opening:
                ProgressView("Loading…")
            case .ready(let viewModel):
                content(viewModel)
            case .failed(let message):
                ContentUnavailableView {
                    Label("Training Data Couldn't Be Opened", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try Again") { Task { await session.open() } }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await session.open() }
    }
}
#endif
