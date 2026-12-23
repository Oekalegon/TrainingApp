import SwiftUI
import TrainingCore

/// The Edit screen of an activity (IOS-119), opened from its ⋯ menu, and by itself for a new
/// activity (IOS-146): title, sport, venue, shoes, relative effort, tags and notes. A joined activity can be split into its
/// parts again here (IOS-121).
struct ActivityEditSheet: View {
    @State var edit: ActivityEdit
    /// What the activity is called without a name of its own, shown in the empty title field.
    let defaultTitle: String
    /// Loads the athlete's own tags, to offer next to the built-in ones (IOS-120).
    let loadOwnTags: () async -> [ActivityTag]
    /// The athlete's shoes (IOS-145).
    let shoes: [Shoe]
    /// Saves the edit; `false` keeps the sheet open with a message.
    let onSave: (ActivityEdit) async -> Bool
    /// Set when the sheet came up by itself for a new activity (IOS-146).
    var new: New?
    /// The activity, whose map type the picker under the map chooses (IOS-149).
    let activityID: UUID
    /// The look saved with the activity (IOS-149).
    var savedMapType: String? = nil
    /// Whether it started at night, for the automatic map type.
    var startedAtNight = false
    /// Whether a map is coming, to keep its room while ``loadMap`` reads it.
    var hasRoute = false
    /// How many parts the activity was joined from; 0 for an ordinary one.
    var joinedPartCount = 0
    /// Splits a joined activity into its parts again; `false` keeps the sheet open with a message.
    var onUndoJoin: (() async -> Bool)?
    @State private var isConfirmingUndoJoin = false
    @State private var isShowingUndoJoinError = false
    /// The map of the activity's route, to help remember it; `nil` without a route or maps. A model of its own:
    /// the activity screen behind draws its map at another size.
    var loadMap: () async -> RouteMapViewModel? = { nil }
    @State private var routeMap: RouteMapViewModel?
    /// What the sheet opened with, to tell whether something was entered.
    @State private var original: ActivityEdit?
    @State private var isConfirmingSkipAll = false
    @Environment(\.dismiss) private var dismiss
    @State private var isSaving = false
    @State private var isShowingSaveError = false
    @State private var ownTags: [ActivityTag] = []
    @State private var newTag = ""
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.activityMapTypes) private var mapTypes
    @State private var isChoosingMapType = false

    /// What the sheet says about an activity that just came in.
    struct New {
        let title: String
        /// When and how long it was, to tell which activity it is.
        let summary: String
        /// Closes this one and those waiting after it; `nil` for the last.
        let skipAll: (() -> Void)?
    }

    var body: some View {
        NavigationStack {
            Form {
                if routeMap != nil || hasRoute || new != nil {
                    Section {
                        if let routeMap {
                            // A picture only: it must not take the form's scrolling.
                            RouteMapView(
                                viewModel: routeMap, topInset: 0, bottomInset: 0, showsCredit: false,
                                sketchesWithoutMap: true, showsLabels: false
                            )
                            // The sheet can come up outside the activity's screen (a new activity), so it says it itself.
                            .environment(\.activityMapType, mapTypes.type(for: activityID, saved: savedMapType))
                            .environment(\.mapIsNight, startedAtNight)
                            .frame(height: 180)
                            .allowsHitTesting(false)
                            // The short credit, as on the header, and not the map's long one.
                            .overlay(alignment: .bottomTrailing) { MapCredit().padding(8) }
                            // The map's credit stays readable inside it.
                            .accessibilityElement(children: .contain)
                            .accessibilityLabel("Map of the route")
                            .listRowInsets(EdgeInsets())
                            // This activity's maps only.
                            Button {
                                isChoosingMapType = true
                            } label: {
                                HStack {
                                    Text("Map Type")
                                    Spacer()
                                    Text(mapTypes.type(for: activityID).title).foregroundStyle(.secondary)
                                    Image(systemName: "chevron.right").appFont(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                                }
                            }
                            .foregroundStyle(.primary)
                        } else if hasRoute {
                            ProgressView()
                                .frame(maxWidth: .infinity, minHeight: 180)
                                .listRowInsets(EdgeInsets())
                        }
                        if let new {
                            Text(new.summary)
                            if let skipAll = new.skipAll {
                                Button("Skip All") {
                                    if hasInput { isConfirmingSkipAll = true } else { skipAll() }
                                }
                                .disabled(isSaving)
                                .confirmationDialog(
                                    "Discard what you entered?", isPresented: $isConfirmingSkipAll,
                                    titleVisibility: .visible
                                ) {
                                    Button("Skip All", role: .destructive, action: skipAll)
                                }
                            }
                        }
                    }
                }
                Section("Title") {
                    TextField(defaultTitle, text: $edit.title)
                        .accessibilityLabel("Title")
                }
                Section("Sport") {
                    sportMenu
                    if !VenueButton.row(for: edit.sport).isEmpty {
                        venueButtons
                    }
                    if ShoeKind.sports.contains(edit.sport), !offeredShoes.isEmpty {
                        Picker("Shoes", selection: $edit.shoeID) {
                            Text("None").tag(nil as UUID?)
                            ForEach(offeredShoes) { shoe in
                                Text(shoe.displayName).tag(shoe.id as UUID?)
                            }
                        }
                    }
                }
                Section("Relative Effort") {
                    RelativeEffortSlider(effort: $edit.perceivedExertion)
                }
                Section("Tags") {
                    TagFlowLayout(spacing: 8) {
                        ForEach(offeredTags, id: \.self) { tag in
                            TagPill(title: tag.displayName, isOn: edit.tags.contains(tag)) {
                                edit.toggle(tag)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    TextField("New Tag", text: $newTag)
                        .accessibilityLabel("New tag")
                        .onSubmit(addNewTag)
                }
                Section("Notes") {
                    TextField("Notes", text: $edit.notes, axis: .vertical)
                        .lineLimit(4...)
                }
                if joinedPartCount > 0, let onUndoJoin {
                    Section {
                        Button("Undo Join", role: .destructive) { isConfirmingUndoJoin = true }
                            .disabled(isSaving)
                            .confirmationDialog(
                                "Split into \(joinedPartCount) parts?", isPresented: $isConfirmingUndoJoin,
                                titleVisibility: .visible
                            ) {
                                Button("Undo Join", role: .destructive) { undoJoin(onUndoJoin) }
                            } message: {
                                if hasInput { Text("What you changed here isn't saved.") }
                            }
                    } footer: {
                        Text("Splits the activity into the \(joinedPartCount) parts it was joined from.")
                    }
                }
            }
            .navigationTitle(new?.title ?? "Edit Activity")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark") {
                        // A tag typed and not confirmed with Return is meant too.
                        addNewTag()
                        isSaving = true
                        Task {
                            if await onSave(edit) {
                                dismiss()
                            } else {
                                isSaving = false
                                isShowingSaveError = true
                            }
                        }
                    }
                    .disabled(isSaving)
                }
            }
            .task { ownTags = await loadOwnTags() }
            .task { routeMap = await loadMap() }
            .onAppear { if original == nil { original = edit } }
            // A swipe can't close the sheet while the save runs, whose failure it has to report.
            // A new activity isn't asked about again, so a swipe mustn't lose what was entered for it; ✕ still does.
            .interactiveDismissDisabled(isSaving || (new != nil && hasInput))
            .sheet(isPresented: $isChoosingMapType) {
                MapTypeSheet(activityID: activityID, savedMapType: savedMapType, startedAtNight: startedAtNight, loadMap: loadMap)
            }
            .alert("Couldn't Undo the Join", isPresented: $isShowingUndoJoinError) {
                Button("OK", role: .cancel) {}
            }
            .alert("Couldn't Save Changes", isPresented: $isShowingSaveError) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    /// Holds off Save, Cancel, a swipe and a second tap while the activity is split: the sheet has to stay to report a failure.
    private func undoJoin(_ onUndoJoin: @escaping () async -> Bool) {
        isSaving = true
        Task {
            if !(await onUndoJoin()) {
                isSaving = false
                isShowingUndoJoinError = true
            }
        }
    }

    private var hasInput: Bool {
        !newTag.isEmpty || original.map { $0 != edit } == true
    }

    /// The pairs in use, and the activity's own when it has been retired since.
    private var offeredShoes: [Shoe] {
        shoes.filter { !$0.isRetired || $0.id == edit.shoeID }
    }

    /// The built-in tags, then the athlete's own: those on other activities and those just added here.
    private var offeredTags: [ActivityTag] {
        ActivityTag.normalized(ActivityTag.builtIn + ownTags + edit.tags)
    }

    private func addNewTag() {
        guard let tag = ActivityTag(newTag) else { return }
        // Spelled as it is already, when it differs only in case.
        let spelled = offeredTags.first { $0 == tag } ?? tag
        edit.add(spelled)
        // Kept in the list when it is turned off again before saving.
        if !spelled.isBuiltIn, !ownTags.contains(spelled) { ownTags.append(spelled) }
        newTag = ""
    }

    /// The selectable sports, plus the activity's own when it's another (e.g. imported from Health).
    private var sportOptions: [Sport] {
        Sport.selectable.contains(edit.sport) ? Sport.selectable : Sport.selectable + [edit.sport]
    }

    /// The sport with its icon, in a row that opens the list: a picker's own row would repeat the section's "Sport".
    private var sportMenu: some View {
        Menu {
            Picker("Sport", selection: Binding(get: { edit.sport }, set: { edit.select($0) })) {
                ForEach(sportOptions, id: \.self) { sport in
                    Label(sport.displayName, systemImage: sport.symbolName).tag(sport)
                }
            }
        } label: {
            HStack {
                Label(edit.sport.displayName, systemImage: edit.sport.symbolName)
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        // The row reads as one of the form's, not as a blue button.
        .tint(.primary)
        .accessibilityLabel("Sport")
        .accessibilityValue(edit.sport.displayName)
    }

    /// The venue as on/off buttons: tapping the one that is on turns it off, leaving the venue unset.
    private var venueButtons: some View {
        // One under the other at the accessibility text sizes, where four don't fit side by side.
        let row = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return VStack(spacing: 8) {
            row {
                ForEach(VenueButton.row(for: edit.sport), id: \.self) { button in
                    let isOn = button.isOn(for: edit.venue)
                    ToggleButton(title: button.title, isOn: isOn) {
                        edit.venue = isOn ? nil : button.venue
                    }
                }
            }
            if let button = VenueButton.row(for: edit.sport).first(where: { $0.isOn(for: edit.venue) }),
               !button.variants(for: edit.sport).isEmpty {
                row {
                    ForEach(button.variants(for: edit.sport), id: \.venue) { variant in
                        ToggleButton(title: variant.title, isOn: edit.venue == variant.venue) {
                            edit.venue = variant.venue
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// A button that shows whether it is on: filled when it is.
private struct ToggleButton: View {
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
                // Small enough for the longest, "Treadmill", at the standard text size, so the four read alike.
                .appFont(.footnote.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity)
                // Takes back some of the button's own side padding, which would otherwise shrink "Treadmill".
                .padding(.horizontal, -6)
        }
    }
}

/// The relative effort as a slider of ten steps, from Easy through Moderate to Max Effort. Not set until the slider is
/// touched, and can be cleared again.
private struct RelativeEffortSlider: View {
    @Binding var effort: Int?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(effort.map(RelativeEffort.text) ?? "Not Set")
                    .foregroundStyle(effort == nil ? .secondary : .primary)
                    .monospacedDigit()
                Spacer()
                if effort != nil {
                    Button("Clear") { effort = nil }
                        .buttonStyle(.borderless)
                }
            }
            Slider(
                value: Binding(
                    get: { Double(effort ?? RelativeEffort.range.lowerBound) },
                    set: { effort = Int($0.rounded()) }),
                in: Double(RelativeEffort.range.lowerBound)...Double(RelativeEffort.range.upperBound), step: 1
            ) {
                Text("Relative Effort")
            } onEditingChanged: { isEditing in
                // A touch that doesn't move the thumb still chooses where it is.
                if isEditing, effort == nil { effort = RelativeEffort.range.lowerBound }
            }
            .accessibilityValue(effort.map(RelativeEffort.text) ?? "Not Set")
            // "Moderate" under the 5, four of the nine steps along.
            ZStack {
                Text("Easy").frame(maxWidth: .infinity, alignment: .leading)
                // Left out at the accessibility text sizes, where it would run into the other two.
                if !dynamicTypeSize.isAccessibilitySize {
                    GeometryReader { proxy in
                        Text("Moderate")
                            .fixedSize()
                            .position(x: proxy.size.width * 4 / 9, y: proxy.size.height / 2)
                    }
                }
                Text("Max Effort").frame(maxWidth: .infinity, alignment: .trailing)
            }
            .appFont(.caption)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
        .padding(.vertical, 4)
    }
}
