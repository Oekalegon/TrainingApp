#if os(macOS)
import SwiftUI
import TrainingCore

/// The library's workouts as an outline (MVP2-162): sport ▸ kind ▸ the athlete's folders ▸ workouts, with rows of the caller's
/// making: the panel beside the calendar and the choice of a workout for a day (MAC-104). Kinds and folders open and shut with a
/// click, remembered on the Mac; while searching every match shows. A workout dragged onto a folder is filed there, onto its kind
/// taken out of its folder, when `fileTemplate` is given.
///
/// Not a `List`: on the Mac its table takes the mouse for itself, and a row with a click action can't be
/// dragged out of it. A plain stack drags like the workouts in the calendar do.
struct LibraryList<Row: View>: View {
    let sections: [WorkoutLibraryViewModel.SportSection]
    /// Whether the sections are a search's matches: then every kind and folder is open.
    var isSearching = false
    /// Files a dragged workout in a folder of a kind (`nil` for none); returns whether it was taken.
    var fileTemplate: ((UUID, String?, WorkoutLibraryViewModel.KindSection) -> Bool)?
    @ViewBuilder let row: (WorkoutLibraryViewModel.Entry) -> Row
    /// The kinds and folders that are open, by id, separated by new lines.
    @AppStorage("libraryOpenGroups.v1") private var openGroups = ""

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(sections) { section in
                    Text(section.sport.displayName)
                        .appFont(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.top, 8)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(section.kinds) { kind in
                        groupRow(
                            id: kind.id, title: kind.kind.displayName, symbol: kind.kind.symbolName, count: kind.count, depth: 0,
                            kind: kind, folder: nil)
                        if isOpen(kind.id) {
                            ForEach(kind.folders) { folder in
                                let folderID = kind.id + "/" + folder.name
                                groupRow(
                                    id: folderID, title: folder.name, symbol: "folder", count: folder.entries.count, depth: 1, kind: kind,
                                    folder: folder.name)
                                if isOpen(folderID) {
                                    ForEach(folder.entries) { entry in
                                        row(entry).padding(.leading, 32)
                                    }
                                }
                            }
                            ForEach(kind.entries) { entry in
                                row(entry).padding(.leading, 16)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 8)
        }
        .frame(maxHeight: .infinity)
    }

    private var openSet: Set<String> { Set(openGroups.split(separator: "\n").map(String.init)) }

    private func isOpen(_ id: String) -> Bool { isSearching || openSet.contains(id) }

    private func toggle(_ id: String) {
        var set = openSet
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
        openGroups = set.sorted().joined(separator: "\n")
    }

    private func groupRow(
        id: String, title: String, symbol: String, count: Int, depth: Int, kind: WorkoutLibraryViewModel.KindSection, folder: String?
    ) -> some View {
        let open = isOpen(id)
        return HStack(spacing: 6) {
            Image(systemName: "chevron.right")
                .appFont(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(open ? 90 : 0))
                .frame(width: 10)
                .accessibilityHidden(true)
            Label(title, systemImage: symbol)
            Spacer()
            Text("\(count)").foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .padding(.leading, CGFloat(depth) * 16)
        .contentShape(Rectangle())
        .onTapGesture { if !isSearching { toggle(id) } }
        .dropDestination(for: String.self) { texts, _ in
            guard let fileTemplate, let text = texts.first, case .template(let templateID) = CalendarDrag(text: text) else { return false }
            return fileTemplate(templateID, folder, kind)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(count == 1 ? "1 workout" : "\(count) workouts")")
        .accessibilityValue(open ? "Open" : "Closed")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if !isSearching { toggle(id) } }
    }
}
#endif
