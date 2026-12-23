import SwiftUI
import PrismaticaCore

struct ShortcutsSheet: View {
    @Environment(\.dismiss) private var dismiss

    private let groups: [(String, [(String, String)])] = [
        ("Generator", [
            ("Space", "Generate a new palette"),
            ("⌘↩", "Generate (from anywhere)"),
            ("L", "Lock or unlock the selected color"),
            ("← →", "Select previous / next color"),
            ("⌥← ⌥→", "Move the selected color"),
            ("Return", "Edit the selected color"),
            ("Delete", "Remove the selected color"),
            ("⌘C / ⇧⌘V", "Copy / paste a color"),
            ("⌘= / ⌘D", "Add / duplicate a color"),
            ("⌥⌘] / ⌥⌘[", "More / fewer colors"),
        ]),
        ("Palette", [
            ("⌘S", "Save to Library"),
            ("⇧⌘S", "Save as a new palette"),
            ("⌘E", "Export"),
            ("⇧⌘I", "Import palettes"),
            ("⌘O", "Open an image"),
            ("⌘Z / ⇧⌘Z", "Undo / redo"),
        ]),
        ("Window", [
            ("⌘1 … ⌘5", "Generator, Library, Images, Contrast, Visualizer"),
            ("⌃⌘I", "Toggle inspector"),
            ("⇧⌘F", "Zen mode (Esc to exit)"),
            ("⌘N / ⇧⌘N", "New window / new palette"),
        ]),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Keyboard Shortcuts").font(.title2.weight(.bold))
            HStack(alignment: .top, spacing: 28) {
                ForEach(groups, id: \.0) { group in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(group.0).font(.headline)
                        ForEach(group.1, id: \.0) { item in
                            HStack(alignment: .firstTextBaseline) {
                                Text(item.0).font(.system(.callout, design: .rounded).weight(.semibold)).frame(width: 96, alignment: .leading)
                                Text(item.1).font(.callout).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(width: 280, alignment: .leading)
                }
            }
            Text("Space and single-letter keys never fire while you are typing in a field or using a control.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
    }
}
