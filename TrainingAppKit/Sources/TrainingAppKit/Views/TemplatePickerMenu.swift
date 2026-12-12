import SwiftUI
import TrainingCore

/// The planned-workout sheet's choice of template (MVP2-162): a menu by sport ▸ kind ▸ folder, as the library has them,
/// instead of one long list.
struct TemplatePickerMenu: View {
    @Binding var selection: WorkoutTemplate?
    let templates: [WorkoutTemplate]

    var body: some View {
        let tree = TemplateTree(templates)
        LabeledContent("Template") {
            Menu {
                ForEach(tree.sports) { sport in
                    Section(tree.sports.count > 1 ? sport.sport.displayName : "") {
                        ForEach(sport.kinds) { kind in
                            Menu {
                                ForEach(kind.folders, id: \.name) { folder in
                                    Menu {
                                        buttons(folder.templates)
                                    } label: {
                                        Label(folder.name, systemImage: "folder")
                                    }
                                }
                                buttons(kind.templates)
                            } label: {
                                Label(kind.kind.displayName, systemImage: kind.kind.symbolName)
                            }
                        }
                    }
                }
            } label: {
                Text(selection?.name ?? "Select a template")
                    .foregroundStyle(selection == nil ? .secondary : .primary)
            }
            #if os(macOS)
            .fixedSize()
            #endif
        }
    }

    @ViewBuilder private func buttons(_ templates: [WorkoutTemplate]) -> some View {
        ForEach(templates) { template in
            Button {
                selection = template
            } label: {
                if template.id == selection?.id {
                    Label(template.name, systemImage: "checkmark")
                } else {
                    Text(template.name)
                }
            }
        }
    }
}
