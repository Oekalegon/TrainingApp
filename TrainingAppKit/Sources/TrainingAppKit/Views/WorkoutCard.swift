import SwiftUI

/// The one card for completed activities and planned workouts (IOS-105, `docs/design/ios-redesign.md`), rendered under
/// its day's header. Its content and words are a ``WorkoutCardModel``.
///
/// Headline: the ``SportBadge`` (sport and intensity; filled when done, open when planned), the name, and at the
/// trailing end the time of day a done workout started; at accessibility text sizes the time goes under the name.
/// Below, under the name (or under the badge when they need the room), the ``WorkoutFigures``: duration, distance
/// when there is one, a climb of more than 50 m and the load (TRIMP), with a done workout's planned values under
/// them. A planned workout has no label saying so (IOS-105): its outline and open badge do.
///
/// A planned workout stands inside a solid outline; one whose day passed without it (missed) has only a thin one,
/// secondary text, a grey badge and no load (``CardStyle``). A plan the Watch sync sent to the Apple Watch has a Watch
/// symbol at the trailing end of the figures, and one whose workout can't go on the Watch a warning line with the
/// reason (MVP2-119). A run's ``IntensityProfile`` is drawn behind all this, along the bottom of the card (IOS-106).
///
/// A `Button` rather than a navigation link: both a done and a planned workout open in a sheet.
struct WorkoutCard: View {
    let model: WorkoutCardModel
    let onSelect: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var titleCapHeight = WorkoutCardStyle.titleCapHeight
    @ScaledMetric(relativeTo: .body) private var titleDescent = WorkoutCardStyle.titleDescent

    private var isMissed: Bool { model.kind == .missed }

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 2) {
                title
                if model.hasFiguresRow {
                    figures
                }
                if let watchProblem = model.watchProblem {
                    // Orange only on the symbol: the reason is read as ordinary secondary text.
                    Label {
                        Text(watchProblem)
                            .foregroundStyle(.secondary)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    .appFont(WorkoutCardStyle.detailFont)
                    .padding(.leading, WorkoutCardStyle.secondLineIndent)
                }
            }
            .cardStyle(model.cardKind) {
                if let profile = model.profile {
                    IntensityProfileView(profile: profile, isPlanned: model.kind == .planned)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.accessibilityLabel)
        .accessibilityValue(model.accessibilityValue)
        .accessibilityHint(model.accessibilityHint)
        .accessibilityAddTraits(.isButton)
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: WorkoutCardStyle.iconSpacing) {
            SportBadge(symbolName: model.symbolName, kind: model.kind, tint: model.intensity?.tint)
                // Beside something under the name, takes no more height than a line of the name and reaches down
                // beside it. With nothing there, the card holds the whole badge.
                .frame(height: model.hasContentUnderName ? titleCapHeight + titleDescent : nil, alignment: .top)
                .topLevelWithTitle()
            // At accessibility sizes the time of day goes under the name, which would otherwise be left a narrow
            // column beside it.
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: WorkoutCardStyle.iconSpacing) { name }
                    timeOfDay
                }
                Spacer(minLength: 0)
            } else {
                name
                Spacer()
                timeOfDay
            }
        }
        .appFont(WorkoutCardStyle.titleFont)
    }

    /// The name, and a done activity's overlap warning.
    @ViewBuilder private var name: some View {
        Text(model.title)
            .bold()
            .foregroundStyle(isMissed ? .secondary : .primary)
        if model.overlapWarning != nil {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }

    @ViewBuilder private var timeOfDay: some View {
        if let timeOfDay = model.timeOfDay {
            Text(timeOfDay)
                .appFont(WorkoutCardStyle.detailFont.monospacedDigit())
                .foregroundStyle(.secondary)
                // At large text sizes the name wraps, not this.
                .lineLimit(1)
                .fixedSize()
        }
    }

    private var figures: some View {
        HStack(alignment: .bottom) {
            WorkoutFigures(figures: model.figures, planned: model.plannedFigures, isColored: !isMissed)
                .frame(maxWidth: .infinity, alignment: .leading)
            if model.isOnWatch {
                Image(systemName: "applewatch")
                    .appFont(WorkoutCardStyle.detailFont)
                    .foregroundStyle(.secondary)
                    // Takes no height beside figures: they close up under the name, and a taller mark would hold
                    // them down.
                    .frame(height: model.figures.isEmpty ? nil : 0, alignment: .bottom)
            }
        }
    }
}
