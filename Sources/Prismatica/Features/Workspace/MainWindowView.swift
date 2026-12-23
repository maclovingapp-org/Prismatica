import SwiftUI
import SwiftData
import ColorEngine
import PrismaticaCore

/// The main window: a Liquid Glass backdrop with the content card and a
/// toggleable floating inspector; workspaces switch from a floating bar in
/// the toolbar.
struct MainWindowView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.undoManager) private var undoManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model = WorkspaceModel()
    @SceneStorage("section") private var storedSection = SidebarSection.generator.rawValue
    @SceneStorage("inspector") private var storedInspector = true
    @SceneStorage("palette") private var storedPalette = ""
    @State private var didRestore = false

    var body: some View {
        @Bindable var model = model
        GeometryReader { proxy in
            let zen = model.isZenMode
            let showInspector = !zen && model.isInspectorPresented
            let inspectorFloats = proxy.size.width < FloatingMetrics.inspectorOverlayThreshold
            HStack(spacing: FloatingMetrics.gap) {
                ZStack(alignment: .trailing) {
                    ContentCard(isZen: zen) {
                        DetailView(model: model)
                    }
                    if showInspector && inspectorFloats {
                        // Solid panel (not glass) over the swatches, so a
                        // slide plus cross-fade is right here.
                        InspectorPanel(model: model, isOverContent: true)
                            .padding(FloatingMetrics.gap)
                            .transition(Motion.transition(.trailing, reduceMotion: reduceMotion))
                    }
                }
                if showInspector && !inspectorFloats {
                    // Glass never fades: the docked panel slides in from
                    // beyond the window edge at full material while the card
                    // narrows beside it. Reduce Motion drops the travel.
                    InspectorPanel(model: model)
                        .transition(reduceMotion ? .identity : .move(edge: .trailing))
                }
            }
            .padding(zen ? 0 : FloatingMetrics.gap)
            // One animation source for the panel, whichever control toggled it
            // (toolbar button, menu, shortcut, Zen).
            .animation(Motion.panel, value: showInspector)
        }
        // Zen hides the toolbar, so the palette runs to the top edge.
        .ignoresSafeArea(.container, edges: model.isZenMode ? .top : [])
        .containerBackground(for: .window) { WindowGlassBackdrop() }
        .navigationTitle(title)
        .navigationSubtitle(subtitle)
        .toolbar { toolbarContent }
        .toolbar(model.isZenMode ? .hidden : .visible, for: .windowToolbar)
        .focusedSceneValue(\.workspace, model)
        .background(KeyboardMonitor(model: model))
        #if DEBUG
        .background(QAHook(model: model, services: services))
        #endif
        .overlay(alignment: .bottom) {
            // The container stays in the tree so the toast's glass can
            // materialize on insert and dissolve on removal (glass never
            // cross-fades). `showToast` drives both inside `Motion.glass`.
            GlassEffectContainer {
                if let toast = model.toast {
                    ToastView(message: toast)
                        .glassEffectTransition(.materialize)
                }
            }
            .padding(.bottom, 28)
            .allowsHitTesting(false)
        }
        .announce(model.toast)
        .overlay(alignment: .top) {
            // Top edge: swatch labels live at the bottom, so nothing is covered.
            // Always present: its glass container decides when the controls
            // materialize.
            ZenControls(model: model)
                .padding(.top, 18)
        }
        .sheet(isPresented: $model.isExportPresented) {
            ExportSheet(palette: model.palette)
        }
        .sheet(isPresented: $model.isShortcutsPresented) {
            ShortcutsSheet()
        }
        .alert(item: $model.alert) { item in
            Alert(title: Text(item.title), message: Text(item.message))
        }
        .onChange(of: model.section) { _, value in storedSection = value.rawValue }
        .onChange(of: model.isInspectorPresented) { _, value in storedInspector = value }
        .onChange(of: model.palette) { _, value in persistScenePalette(value) }
        .onChange(of: undoManager, initial: true) { _, manager in model.undoManager = manager }
        .onAppear(perform: restoreSceneState)
        .onOpenURL { url in openURL(url) }
        .task {
            if let warning = services.storageWarning {
                model.alert = AlertItem(title: "Library unavailable", message: warning)
                services.storageWarning = nil
            }
        }
    }

    /// The Library and Images workspaces aren't about the working palette,
    /// so they show their own name; the others title the palette.
    private var title: String {
        switch model.section {
        case .library: "Library"
        case .images: "Images"
        default: model.palette.name
        }
    }

    private var subtitle: String {
        if model.section == .library { return "Saved palettes" }
        if model.section == .images { return model.images.image?.name ?? "Extract a palette from an image" }
        var parts = ["\(model.count) colors"]
        if model.lockedCount > 0 { parts.append("\(model.lockedCount) locked") }
        if model.linkedLibraryID == nil {
            parts.append("Not saved")
        } else if model.hasUnsavedChanges {
            parts.append("Edited")
        }
        return parts.joined(separator: " · ")
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            SectionSwitcher(model: model)
        }
        .visibilityPriority(.high)
        switch model.section {
        case .generator:
            GeneratorToolbar(model: model, library: services.library)
        case .library:
            LibraryToolbar(state: model.library)
        case .images:
            ImagesToolbar(images: model.images)
        case .contrast:
            ContrastToolbar(model: model)
        case .visualizer:
            VisualizerToolbar(model: model)
        }
        ToolbarSpacer(.fixed)
        ToolbarItem(placement: .primaryAction) {
            Button {
                withAnimation(Motion.panel) { model.isInspectorPresented.toggle() }
            } label: {
                Label(model.isInspectorPresented ? "Hide Inspector" : "Show Inspector", systemImage: "sidebar.trailing")
            }
            .help("Show or hide the inspector (⌃⌘I)")
        }
    }

    // MARK: Scene restoration

    private func restoreSceneState() {
        guard !didRestore else { return }
        didRestore = true
        if let section = SidebarSection(rawValue: storedSection) { model.section = section }
        model.isInspectorPresented = storedInspector
        if let data = storedPalette.data(using: .utf8),
           let saved = try? JSONDecoder().decode(ScenePalette.self, from: data), !saved.document.swatches.isEmpty {
            model.palette = saved.document
            model.linkedLibraryID = saved.linkedLibraryID
            model.hasUnsavedChanges = saved.hasUnsavedChanges
            model.selectedSwatchID = saved.document.swatches.first?.id
        }
        PrismaticaOnboarding.showIfNeeded()
    }

    private func persistScenePalette(_ palette: PaletteDocument) {
        let scene = ScenePalette(document: palette, linkedLibraryID: model.linkedLibraryID, hasUnsavedChanges: model.hasUnsavedChanges)
        if let data = try? JSONEncoder().encode(scene), let string = String(data: data, encoding: .utf8) {
            storedPalette = string
        }
    }

    private func openURL(_ url: URL) {
        do {
            let palettes = try PaletteImporter.importText(url.absoluteString)
            if let first = palettes.first {
                model.replacePalette(with: first, linkTo: nil, actionName: "Open Link")
            }
        } catch {
            model.alert = AlertItem(title: "Couldn’t open that link", message: error.localizedDescription)
        }
    }
}

/// The per-window palette persisted with the scene for state restoration.
private struct ScenePalette: Codable {
    var document: PaletteDocument
    var linkedLibraryID: UUID?
    var hasUnsavedChanges: Bool
}

struct DetailView: View {
    @Bindable var model: WorkspaceModel

    var body: some View {
        Group {
            switch model.section {
            case .generator: GeneratorCanvas(model: model)
            case .library: LibraryView(model: model)
            case .images: ImageExtractionView(model: model)
            case .contrast: ContrastLabView(model: model)
            case .visualizer: VisualizerView(model: model)
            }
        }
        // A constant, fully flexible size keeps the split view's column
        // constraints stable when the section (and content type) changes.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }
}

/// Minimal floating controls shown in Zen mode. The glass container is
/// always in the tree; the controls inside it are inserted with Zen mode so
/// their glass materializes and dissolves instead of fading. No opacity is
/// ever applied to the glass or its ancestors (that flattens the material).
struct ZenControls: View {
    @Bindable var model: WorkspaceModel

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            if model.isZenMode {
                HStack(spacing: 12) {
                    Button {
                        model.generate()
                    } label: {
                        Label("Generate", systemImage: "sparkles")
                            .padding(.horizontal, 6)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .help("Generate a new palette (Space)")

                    Button {
                        withAnimation(Motion.panel) { model.isZenMode = false }
                    } label: {
                        Label("Exit Zen Mode", systemImage: "arrow.down.right.and.arrow.up.left")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                    .help("Exit Zen mode (Esc)")
                }
                .glassEffectTransition(.materialize)
            }
        }
    }
}
