import MaclovingOnboarding
import SwiftUI
import ColorEngine
import PrismaticaCore

/// Menu bar commands. Every command routes to the key window's workspace via
/// `@FocusedValue`, so multiple windows keep independent palettes.
struct AppCommands: Commands {
    let services: AppServices
    @FocusedValue(\.workspace) private var workspace
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        TextEditingCommands()

        CommandGroup(replacing: .newItem) {
            Button("New Window") { openWindow(id: "workspace") }
                .keyboardShortcut("n")
            Button("New Palette") { workspace?.newPalette() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(workspace == nil)
        }

        CommandGroup(after: .saveItem) {
            Button("Save to Library") {
                workspace?.save(to: services.library)
            }
            .keyboardShortcut("s")
            .disabled(workspace == nil)
            Button("Save as New Palette") {
                workspace?.save(to: services.library, asNew: true)
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])
            .disabled(workspace == nil)
        }

        CommandGroup(replacing: .importExport) {
            Button("Import Palettes…") { workspace?.library.isImporterPresented = true; workspace?.section = .library }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(workspace == nil)
            Button("Import from Clipboard") { workspace?.library.pendingClipboardImport = true; workspace?.section = .library }
                .disabled(workspace == nil)
            Button("Open Image…") { workspace?.images.isOpenPanelRequested = true; workspace?.section = .images }
                .keyboardShortcut("o")
                .disabled(workspace == nil)
            Divider()
            Button("Export…") { workspace?.isExportPresented = true }
                .keyboardShortcut("e")
                .disabled(workspace == nil)
        }

        CommandMenu("Palette") {
            Button("Generate") { workspace?.generate() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(workspace == nil)
            Text("Press Space on the canvas to generate")
            Divider()
            Button(workspace?.selectedSwatch?.isLocked == true ? "Unlock Color" : "Lock Color") { workspace?.toggleLock() }
                .keyboardShortcut("l")
                .disabled(workspace?.selectedSwatch == nil)
            Button("Lock All") { workspace?.setAllLocked(true) }
                .disabled(workspace == nil)
            Button("Unlock All") { workspace?.setAllLocked(false) }
                .disabled(workspace == nil)
            Divider()
            Button("Add Color") { workspace?.addSwatch() }
                .keyboardShortcut("=", modifiers: .command)
                .disabled(workspace?.canAdd != true)
            Button("Duplicate Color") { workspace?.duplicateSwatch() }
                .keyboardShortcut("d")
                .disabled(workspace?.canAdd != true || workspace?.selectedSwatch == nil)
            Button("Remove Color") { workspace?.removeSwatch() }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(workspace?.canRemove != true || workspace?.selectedSwatch == nil)
            Button("Move Color Left") { workspace?.moveSelected(by: -1) }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                .disabled(workspace?.selectedSwatch == nil)
            Button("Move Color Right") { workspace?.moveSelected(by: 1) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                .disabled(workspace?.selectedSwatch == nil)
            Menu("Palette Size") {
                ForEach(GenerationRequest.minimumSize...GenerationRequest.maximumSize, id: \.self) { n in
                    Button("\(n) Colors\(workspace?.count == n ? " ✓" : "")") { workspace?.setPaletteSize(n) }
                }
            }
            .disabled(workspace == nil)
            Button("More Colors") { workspace.map { $0.setPaletteSize($0.count + 1) } }
                .keyboardShortcut("]", modifiers: [.command, .option])
                .disabled(workspace?.canAdd != true)
            Button("Fewer Colors") { workspace.map { $0.setPaletteSize($0.count - 1) } }
                .keyboardShortcut("[", modifiers: [.command, .option])
                .disabled(workspace?.canRemove != true)
            Divider()
            Menu("Copy Color As") {
                ForEach(ColorFormat.allCases) { format in
                    Button(format.displayName) { workspace?.copy(format: format) }
                }
            }
            .disabled(workspace?.selectedSwatch == nil)
            Button("Paste Color") { workspace?.pasteColor() }
                .keyboardShortcut("v", modifiers: [.command, .shift])
                .disabled(workspace == nil)
            Divider()
            if let workspace {
                Picker("Harmony", selection: Binding(get: { workspace.settings.harmony }, set: { workspace.settings.harmony = $0 })) {
                    ForEach(HarmonyMethod.allCases) { Text($0.displayName).tag($0) }
                }
                Picker("Style", selection: Binding(get: { workspace.settings.style }, set: { workspace.settings.style = $0 })) {
                    ForEach(StyleProfile.allCases) { Text($0.displayName).tag($0) }
                }
                Toggle("Semantic Roles", isOn: Binding(get: { workspace.settings.semanticMode }, set: { workspace.setSemanticMode($0) }))
                Toggle("Allow Wide Gamut (Display P3)", isOn: Binding(get: { workspace.settings.wideGamut }, set: { workspace.settings.wideGamut = $0 }))
            }
            Button("Reset Generator Adjustments") { workspace?.resetGeneratorAdjustments() }
                .disabled(workspace == nil)
        }

        CommandGroup(after: .sidebar) {
            Button(workspace?.isInspectorPresented == false ? "Show Inspector" : "Hide Inspector") {
                guard let workspace else { return }
                withAnimation(Motion.panel) { workspace.isInspectorPresented.toggle() }
            }
            .keyboardShortcut("i", modifiers: [.command, .control])
            .disabled(workspace == nil || workspace?.isZenMode == true)
            Divider()
            Button(workspace?.isZenMode == true ? "Exit Zen Mode" : "Enter Zen Mode") {
                guard let workspace else { return }
                withAnimation(Motion.panel) { workspace.isZenMode.toggle() }
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .disabled(workspace == nil)
            Divider()
            ForEach(SidebarSection.allCases) { section in
                Button(section.title) { workspace?.section = section }
                    .keyboardShortcut(section.shortcut)
                    .disabled(workspace == nil)
            }
            Divider()
        }

        CommandGroup(replacing: .help) {
            Button(MaclovingOnboarding.welcomeTitle) { PrismaticaOnboarding.show() }
            Button("Keyboard Shortcuts") { workspace?.isShortcutsPresented = true }
                .keyboardShortcut("/", modifiers: .command)
        }
    }
}
