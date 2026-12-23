import SwiftUI

/// Where the athlete chooses how an activity's maps look (IOS-149): the route drawn in each look, side by side, and the chosen one
/// has a border and a check mark. Automatic is a switch under them. It opens from the edit sheet's Map Type row, and the choice is
/// of this activity alone (``ActivityMapTypes``).
struct MapTypeSheet: View {
    let activityID: UUID
    /// The look saved with the activity.
    var savedMapType: String? = nil
    /// Whether the activity started at night, for Automatic.
    let startedAtNight: Bool
    /// Reads the map of the route, which each tile draws in its look. The sheet makes its own, since the tiles are another size
    /// than the activity's pictures.
    let loadMap: () async -> RouteMapViewModel?
    @State private var map: RouteMapViewModel?
    @Environment(\.activityMapTypes) private var mapTypes
    @Environment(\.dismiss) private var dismiss

    private var chosen: MapType { mapTypes.type(for: activityID, saved: savedMapType) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(MapType.tiles) { type in
                            tile(type)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                    .listRowBackground(Color.clear)
                }
                Section {
                    Toggle("Automatic", isOn: Binding(
                        get: { chosen == .automatic },
                        set: { mapTypes.set(chosen.settingAutomatic($0, isNight: startedAtNight), for: activityID) }))
                } footer: {
                    Text("Automatic uses the dark map for an activity that started between sunset and sunrise, and the standard map otherwise.")
                }
                Section {
                    MapTerrainToggles()
                } header: {
                    Text("All Maps")
                } footer: {
                    Text("The shape of the land, where the Mac has sent the heights of the map.")
                }
            }
            .task { if map == nil { map = await loadMap() } }
            .navigationTitle("Map Type")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium])
    }

    private func tile(_ type: MapType) -> some View {
        let isSelected = chosen.selectedTile(isNight: startedAtNight) == type
        return Button {
            mapTypes.set(type, for: activityID)
        } label: {
            VStack(spacing: 6) {
                picture(type)
                    .frame(height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: isSelected ? 3 : 1)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .appFont(.title3)
                                .foregroundStyle(.white, Color.accentColor)
                                .padding(6)
                                .accessibilityHidden(true)
                        }
                    }
                Text(type.title).appFont(.footnote).foregroundStyle(isSelected ? Color.accentColor : .primary)
            }
            // The picture doesn't take touches (it is a map), so the whole tile is what the button is.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(type.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder private func picture(_ type: MapType) -> some View {
        if let map {
            RouteMapView(
                viewModel: map, topInset: 0, bottomInset: 0, showsCredit: false, sketchesWithoutMap: true, showsLabels: false
            )
            .environment(\.activityMapType, type)
            .environment(\.mapIsNight, false)
            .allowsHitTesting(false)
        } else {
            Color.secondary.opacity(0.15).overlay { ProgressView() }
        }
    }
}
