import SwiftUI
import ColorEngine
import PrismaticaCore

enum SidebarSection: String, CaseIterable, Identifiable, Codable {
    case generator, library, images, contrast, visualizer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .generator: "Generator"
        case .library: "Library"
        case .images: "Images"
        case .contrast: "Contrast"
        case .visualizer: "Visualizer"
        }
    }

    var symbol: String {
        switch self {
        case .generator: "swatchpalette"
        case .library: "books.vertical"
        case .images: "photo.on.rectangle.angled"
        case .contrast: "circle.lefthalf.striped.horizontal"
        case .visualizer: "rectangle.3.group"
        }
    }

    /// ⌘1…⌘5 navigation.
    var shortcut: KeyEquivalent {
        switch self {
        case .generator: "1"
        case .library: "2"
        case .images: "3"
        case .contrast: "4"
        case .visualizer: "5"
        }
    }
}

struct HistoryEntry: Identifiable, Hashable {
    let id = UUID()
    let swatches: [Swatch]
    let seed: UInt64?
    let date: Date
    let label: String
}

enum InspectorTab: String, CaseIterable, Identifiable {
    case color, palette
    var id: String { rawValue }
    var title: String { self == .color ? "Color" : "Palette" }
}

struct AlertItem: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

/// One window's in-progress work: the palette on the canvas, its selection,
/// generator configuration, session history and undo integration. Each
/// window owns its own model; the saved library is shared through SwiftData.
@Observable
final class WorkspaceModel {
    static let maximumHistory = 120

    // MARK: Document
    var palette: PaletteDocument
    /// The library record this palette was opened from or saved to.
    var linkedLibraryID: UUID?
    var hasUnsavedChanges = false

    // MARK: UI state
    var selectedSwatchID: UUID?
    var section: SidebarSection = .generator
    var isInspectorPresented = true
    var isZenMode = false
    var columnWeights: [UUID: Double] = [:]
    var draggingSwatchID: UUID?
    var editingSwatchID: UUID?
    var isExportPresented = false
    var isSaveSheetPresented = false
    var toast: String?
    var alert: AlertItem?
    var isShortcutsPresented = false
    var isHistoryPresented = false
    var inspectorTab: InspectorTab = .color

    // MARK: Feature state
    let library = LibraryState()
    let images = ImageExtractionModel()
    let visualizer = VisualizerState()
    let contrastLab = ContrastLabState()

    // MARK: Generator
    var settings: GeneratorSettings {
        didSet { if settings != oldValue { settings.save() } }
    }
    private(set) var lastDiagnostics: GenerationDiagnostics?
    private(set) var isGenerating = false
    private(set) var currentSeed: UInt64?
    private(set) var intentSummary: [String] = []
    private(set) var intentSeedColors: [ColorValue] = []
    private(set) var usedOnDeviceModel = false
    private(set) var history: [HistoryEntry] = []

    // MARK: Infrastructure
    weak var undoManager: UndoManager?
    private var generationTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var seedStream: SplitMix64
    private var coalescing: (key: String, date: Date)?

    init(palette: PaletteDocument? = nil, settings: GeneratorSettings = .load()) {
        self.settings = settings
        seedStream = SplitMix64(state: UInt64(Date().timeIntervalSince1970 * 1000) ^ UInt64.random(in: 0...UInt64.max))
        if let palette {
            self.palette = palette
        } else {
            self.palette = PaletteDocument(name: "Untitled Palette", swatches: [])
        }
        if self.palette.swatches.isEmpty {
            let stored = UserDefaults.standard.integer(forKey: PreferenceKey.defaultPaletteSize)
            let size = stored == 0 ? GenerationRequest.defaultSize
                : min(max(stored, GenerationRequest.minimumSize), GenerationRequest.maximumSize)
            let seed = seedStream.next()
            let request = GenerationRequest(size: size, harmony: settings.harmony,
                                            customHarmony: settings.customHarmony, style: settings.style,
                                            preferences: settings.preferences, gamut: settings.gamut,
                                            roles: settings.semanticMode ? SemanticRole.defaultRoles(forSize: size) : nil,
                                            semanticTheme: settings.semanticTheme, textContrast: settings.textContrast, seed: seed)
            // The first palette is generated synchronously (≈ 2 ms) so the window never opens empty.
            if let result = try? PaletteGenerator.shared.generate(request) {
                self.palette.swatches = result.colors.enumerated().map { Swatch(color: $1, role: result.roles?[$0]) }
                self.palette.source = .generated(seed: seed, harmony: settings.harmony, style: settings.style)
                lastDiagnostics = result.diagnostics
                currentSeed = seed
                history = [HistoryEntry(swatches: self.palette.swatches, seed: seed, date: Date(), label: result.diagnostics.templateName)]
            } else {
                self.palette.swatches = ["#264653", "#2A9D8F", "#E9C46A", "#F4A261", "#E76F51"].compactMap { ColorValue(hex: $0) }.map { Swatch(color: $0) }
            }
        }
        selectedSwatchID = self.palette.swatches.first?.id
    }

    // MARK: - Derived

    var swatches: [Swatch] { palette.swatches }
    var colors: [ColorValue] { palette.colors }
    var count: Int { palette.swatches.count }
    var canAdd: Bool { count < GenerationRequest.maximumSize }
    var canRemove: Bool { count > GenerationRequest.minimumSize }

    var selectedSwatch: Swatch? {
        guard let id = selectedSwatchID else { return nil }
        return palette.swatches.first { $0.id == id }
    }

    var selectedIndex: Int? {
        guard let id = selectedSwatchID else { return nil }
        return palette.swatches.firstIndex { $0.id == id }
    }

    func index(of id: UUID) -> Int? { palette.swatches.firstIndex { $0.id == id } }

    var lockedCount: Int { palette.swatches.filter(\.isLocked).count }

    // MARK: - Undo

    private struct Snapshot {
        var palette: PaletteDocument
        var linkedLibraryID: UUID?
        var selected: UUID?
        var unsaved: Bool
    }

    private var snapshot: Snapshot {
        Snapshot(palette: palette, linkedLibraryID: linkedLibraryID, selected: selectedSwatchID, unsaved: hasUnsavedChanges)
    }

    private func restore(_ s: Snapshot, actionName: String) {
        let current = snapshot
        withAnimation(Motion.content) {
            palette = s.palette
            linkedLibraryID = s.linkedLibraryID
            selectedSwatchID = s.selected.flatMap { id in s.palette.swatches.contains { $0.id == id } ? id : nil }
                ?? s.palette.swatches.first?.id
            hasUnsavedChanges = s.unsaved
        }
        registerUndo(returningTo: current, actionName: actionName)
    }

    private func registerUndo(returningTo s: Snapshot, actionName: String) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { target in
            target.restore(s, actionName: actionName)
        }
        undoManager.setActionName(actionName)
    }

    /// Applies `change` as one undoable step. Edits sharing a `coalescingKey`
    /// within 1.2 s (e.g. dragging a slider) collapse into a single undo step.
    /// Animated edits use `Motion.content` unless the caller names a token
    /// (a drag reorder uses `Motion.reorder`); continuous edits pass
    /// `animated: false` so they track the pointer 1:1.
    func perform(_ actionName: String, coalescingKey: String? = nil, animated: Bool = true, animation: Animation? = nil,
                 _ change: (inout PaletteDocument) -> Void) {
        let before = snapshot
        var next = palette
        change(&next)
        guard next != palette else { return }
        if animated {
            withAnimation(animation ?? Motion.content) { palette = next }
        } else {
            palette = next
        }
        hasUnsavedChanges = true
        if let key = coalescingKey, let last = coalescing, last.key == key, Date().timeIntervalSince(last.date) < 1.2 {
            coalescing = (key, Date())
            return
        }
        coalescing = coalescingKey.map { ($0, Date()) }
        registerUndo(returningTo: before, actionName: actionName)
    }

    // MARK: - Generation

    func makeRequest(seed: UInt64, size: Int? = nil, lockOverride: [Int: ColorValue]? = nil) -> GenerationRequest {
        let n = size ?? count
        var locked: [Int: ColorValue] = [:]
        if let lockOverride {
            locked = lockOverride
        } else {
            for (i, s) in palette.swatches.enumerated() where s.isLocked && i < n { locked[i] = s.color }
        }
        var roles: [SemanticRole]?
        if settings.semanticMode {
            let defaults = SemanticRole.defaultRoles(forSize: n)
            roles = (0..<n).map { i in
                if i < palette.swatches.count, let r = palette.swatches[i].role { return r }
                return defaults[i]
            }
        }
        return GenerationRequest(size: n, locked: locked, seedColors: intentSeedColors, harmony: settings.harmony,
                                 customHarmony: settings.customHarmony, style: settings.style,
                                 preferences: settings.preferences, gamut: settings.gamut, roles: roles,
                                 semanticTheme: settings.semanticTheme, textContrast: settings.textContrast,
                                 recentPalettes: history.suffix(8).map { $0.swatches.map(\.color) }, seed: seed)
    }

    /// Generates a new palette honoring locks (Space).
    func generate(seed explicitSeed: UInt64? = nil) {
        if section == .library || section == .images { section = .generator }
        let seed = explicitSeed ?? seedStream.next()
        let request = makeRequest(seed: seed)
        generationTask?.cancel()
        isGenerating = true
        generationTask = Task { [weak self] in
            do {
                let result = try await GenerationService.generate(request)
                guard !Task.isCancelled, let self else { return }
                self.apply(result, seed: seed, request: request)
            } catch is CancellationError {
                return
            } catch {
                self?.alert = AlertItem(title: "Couldn’t generate a palette", message: error.localizedDescription)
            }
            self?.isGenerating = false
        }
    }

    private func apply(_ result: GenerationResult, seed: UInt64, request: GenerationRequest) {
        perform("Generate Palette") { doc in
            var swatches: [Swatch] = []
            for (i, color) in result.colors.enumerated() {
                if i < doc.swatches.count {
                    var s = doc.swatches[i]
                    if !s.isLocked {
                        s.color = color
                        s.customName = nil
                    }
                    if let roles = result.roles { s.role = roles[i] }
                    swatches.append(s)
                } else {
                    swatches.append(Swatch(color: color, role: result.roles?[i]))
                }
            }
            doc.swatches = swatches
            doc.source = .generated(seed: seed, harmony: request.harmony, style: request.style)
        }
        lastDiagnostics = result.diagnostics
        currentSeed = seed
        pushHistory(label: result.diagnostics.templateName, seed: seed)
    }

    private func pushHistory(label: String, seed: UInt64?) {
        history.append(HistoryEntry(swatches: palette.swatches, seed: seed, date: Date(), label: label))
        if history.count > Self.maximumHistory { history.removeFirst(history.count - Self.maximumHistory) }
    }

    func restoreHistory(_ entry: HistoryEntry) {
        perform("Restore Palette") { doc in
            doc.swatches = entry.swatches
        }
        currentSeed = entry.seed
        if !palette.swatches.contains(where: { $0.id == selectedSwatchID }) { selectedSwatchID = palette.swatches.first?.id }
    }

    func clearHistory() {
        history = history.suffix(1)
    }

    /// Reproduces a palette from a typed seed (numbers, or any text hashed stably).
    func generate(fromSeedText text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let seed = UInt64(trimmed) ?? StableHash.fnv1a(trimmed)
        generate(seed: seed)
    }

    func applyInterpretation(_ interpretation: DescribeService.Interpretation, text: String) {
        var request = makeRequest(seed: 0)
        interpretation.intent.apply(to: &request)
        settings.style = request.style
        settings.harmony = request.harmony
        settings.preferences = request.preferences
        if interpretation.intent.semantic == true { settings.semanticMode = true }
        intentSeedColors = interpretation.intent.seedColors
        intentSummary = interpretation.intent.matchedConcepts
        usedOnDeviceModel = interpretation.usedOnDeviceModel
        generate(seed: PaletteDescriptionParser.seed(for: text))
    }

    func clearIntent() {
        intentSeedColors = []
        intentSummary = []
        usedOnDeviceModel = false
    }

    func resetGeneratorAdjustments() {
        settings.preferences = GenerationPreferences()
        settings.customHarmony = CustomHarmony()
        clearIntent()
    }

    // MARK: - Size

    /// Changes the number of swatches. Shrinking removes unlocked, unselected
    /// swatches from the end first; growing asks the engine to fill new slots
    /// around the existing colors (all treated as locks).
    func setPaletteSize(_ newSize: Int) {
        let target = min(max(newSize, GenerationRequest.minimumSize), GenerationRequest.maximumSize)
        guard target != count else { return }
        if target < count {
            perform("Change Palette Size") { doc in
                while doc.swatches.count > target {
                    if let i = doc.swatches.lastIndex(where: { !$0.isLocked && $0.id != selectedSwatchID }) {
                        doc.swatches.remove(at: i)
                    } else if let i = doc.swatches.lastIndex(where: { $0.id != selectedSwatchID }) {
                        doc.swatches.remove(at: i)
                    } else {
                        doc.swatches.removeLast()
                    }
                }
            }
            return
        }
        var locks: [Int: ColorValue] = [:]
        for (i, s) in palette.swatches.enumerated() { locks[i] = s.color }
        let request = makeRequest(seed: seedStream.next(), size: target, lockOverride: locks)
        generationTask?.cancel()
        // The task that would have turned this off was just cancelled.
        isGenerating = false
        generationTask = Task { [weak self] in
            guard let result = try? await GenerationService.generate(request), !Task.isCancelled, let self else { return }
            self.perform("Change Palette Size") { doc in
                // Colors may have been added by hand while these were being made.
                guard doc.swatches.count < result.colors.count else { return }
                for i in doc.swatches.count..<result.colors.count {
                    doc.swatches.append(Swatch(color: result.colors[i], role: result.roles?[i]))
                }
            }
        }
    }

    // MARK: - Swatch operations

    func select(_ id: UUID?) { selectedSwatchID = id }

    func selectAdjacent(_ offset: Int) {
        guard !palette.swatches.isEmpty else { return }
        let current = selectedIndex ?? 0
        let next = min(max(current + offset, 0), palette.swatches.count - 1)
        selectedSwatchID = palette.swatches[next].id
    }

    func toggleLock(_ id: UUID? = nil) {
        guard let id = id ?? selectedSwatchID, let i = index(of: id) else { return }
        let locking = !palette.swatches[i].isLocked
        perform(locking ? "Lock Color" : "Unlock Color", animation: Motion.hover) { $0.swatches[i].isLocked = locking }
    }

    func setAllLocked(_ locked: Bool) {
        perform(locked ? "Lock All" : "Unlock All", animation: Motion.hover) { doc in
            for i in doc.swatches.indices { doc.swatches[i].isLocked = locked }
        }
    }

    /// Inserts a color after `id` (or at the end), interpolated in OKLCH
    /// between its neighbours so the new swatch belongs to the palette.
    func addSwatch(after id: UUID? = nil) {
        guard canAdd else { return }
        let anchor = id.flatMap(index(of:)) ?? selectedIndex ?? (count - 1)
        let left = palette.swatches[max(0, anchor)].color
        let newColor: ColorValue
        if anchor + 1 < count {
            newColor = GradientInterpolator.interpolate(left, palette.swatches[anchor + 1].color, t: 0.5, gamut: settings.gamut)
        } else if anchor > 0 {
            // Extrapolate one step beyond the last pair, kept in gamut.
            let prev = palette.swatches[anchor - 1].color
            let l = ColorMath.clamp(left.oklch.l + (left.oklch.l - prev.oklch.l) * 0.6, 0.08, 0.97)
            newColor = GamutMapper.strictlyReduceChroma(left.withOKLCH(l: l, h: left.oklch.h + 12), to: settings.gamut)
        } else {
            newColor = ColorVariations.make(left, kind: .luminance, steps: 5, gamut: settings.gamut)[3]
        }
        let swatch = Swatch(color: newColor)
        perform("Add Color") { $0.swatches.insert(swatch, at: min(anchor + 1, $0.swatches.count)) }
        selectedSwatchID = swatch.id
    }

    func removeSwatch(_ id: UUID? = nil) {
        guard canRemove, let id = id ?? selectedSwatchID, let i = index(of: id) else { return }
        perform("Remove Color") { $0.swatches.remove(at: i) }
        columnWeights[id] = nil
        let next = min(i, count - 1)
        selectedSwatchID = palette.swatches.indices.contains(next) ? palette.swatches[next].id : nil
    }

    func duplicateSwatch(_ id: UUID? = nil) {
        guard canAdd, let id = id ?? selectedSwatchID, let i = index(of: id) else { return }
        var copy = palette.swatches[i]
        copy.id = UUID()
        copy.isLocked = false
        perform("Duplicate Color") { $0.swatches.insert(copy, at: i + 1) }
        selectedSwatchID = copy.id
    }

    func moveSwatch(_ id: UUID, to destination: Int, animation: Animation? = nil) {
        guard let from = index(of: id) else { return }
        let to = min(max(destination, 0), count - 1)
        guard from != to else { return }
        perform("Move Color", coalescingKey: "move-\(id)", animation: animation) { doc in
            let s = doc.swatches.remove(at: from)
            doc.swatches.insert(s, at: to)
        }
    }

    func moveSelected(by offset: Int) {
        guard let id = selectedSwatchID, let i = index(of: id) else { return }
        moveSwatch(id, to: i + offset)
    }

    func setColor(_ color: ColorValue, for id: UUID, actionName: String = "Edit Color", coalesce: Bool = true) {
        guard let i = index(of: id) else { return }
        var c = color
        if !settings.wideGamut && !c.isInGamut(.sRGB) && c.authoredSpace == .sRGB {
            c = GamutMapper.map(c, to: .sRGB)
        }
        // Continuous edits (sliders, fields) track 1:1 with no animation;
        // one-shot edits (apply a suggestion, fix contrast, drop, paste)
        // ease to the new color.
        perform(actionName, coalescingKey: coalesce ? "color-\(id)" : nil, animated: !coalesce) { doc in
            doc.swatches[i].color = c
            doc.swatches[i].customName = nil
        }
    }

    func rename(_ id: UUID, to name: String) {
        guard let i = index(of: id) else { return }
        let value = name.trimmingCharacters(in: .whitespaces)
        perform("Rename Color", coalescingKey: "name-\(id)", animated: false) { $0.swatches[i].customName = value.isEmpty ? nil : value }
    }

    func setRole(_ role: SemanticRole?, for id: UUID) {
        guard let i = index(of: id) else { return }
        perform("Set Role", animated: false) { $0.swatches[i].role = role }
    }

    func setSemanticMode(_ enabled: Bool) {
        settings.semanticMode = enabled
        guard enabled else { return }
        let defaults = SemanticRole.defaultRoles(forSize: count)
        perform("Assign Roles", animated: false) { doc in
            for i in doc.swatches.indices where doc.swatches[i].role == nil {
                doc.swatches[i].role = i < defaults.count ? defaults[i] : nil
            }
        }
    }

    func renamePalette(_ name: String) {
        let value = name.trimmingCharacters(in: .whitespaces)
        perform("Rename Palette", coalescingKey: "palette-name", animated: false) { $0.name = value.isEmpty ? "Untitled Palette" : value }
    }

    /// Replaces the whole palette (open from library, image, import) as one undoable step.
    func replacePalette(with document: PaletteDocument, linkTo libraryID: UUID?, actionName: String = "Open Palette") {
        let before = snapshot
        withAnimation(Motion.content) {
            palette = document
            linkedLibraryID = libraryID
            selectedSwatchID = document.swatches.first?.id
        }
        hasUnsavedChanges = libraryID == nil
        registerUndo(returningTo: before, actionName: actionName)
        pushHistory(label: actionName, seed: nil)
        section = .generator
    }

    func newPalette() {
        let before = snapshot
        palette = PaletteDocument(name: "Untitled Palette", swatches: palette.swatches.map { var s = $0; s.isLocked = false; s.customName = nil; return s })
        linkedLibraryID = nil
        registerUndo(returningTo: before, actionName: "New Palette")
        clearIntent()
        section = .generator
        generate()
    }

    // MARK: - Clipboard

    func copy(_ id: UUID? = nil, format explicitFormat: ColorFormat? = nil) {
        guard let id = id ?? selectedSwatchID, let s = palette.swatches.first(where: { $0.id == id }) else { return }
        let format = explicitFormat
            ?? ColorFormat(rawValue: UserDefaults.standard.string(forKey: PreferenceKey.copyFormat) ?? "") ?? .hex
        Pasteboard.copy(s.color, format: format)
        showToast("Copied \(ColorFormatter.string(s.color, format: format))")
    }

    func pasteColor() {
        guard let color = Pasteboard.color() else {
            showToast("Clipboard has no color")
            return
        }
        if let id = selectedSwatchID, let i = index(of: id), !palette.swatches[i].isLocked {
            setColor(color, for: id, actionName: "Paste Color", coalesce: false)
        } else if canAdd {
            let swatch = Swatch(color: color)
            perform("Paste Color") { $0.swatches.append(swatch) }
            selectedSwatchID = swatch.id
        }
    }

    func showToast(_ message: String) {
        // Inserted and removed inside the same token so the glass capsule
        // materializes and dissolves symmetrically; a new message while one
        // is showing retargets in place instead of popping.
        withAnimation(Motion.glass) { toast = message }
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.glass) { self?.toast = nil }
        }
    }

    // MARK: - Library

    @discardableResult
    func save(to library: PaletteLibrary, asNew: Bool = false) -> Bool {
        do {
            var doc = palette
            if asNew || linkedLibraryID == nil {
                doc.id = UUID()
                doc.createdAt = Date()
                doc.isSample = false
                if asNew, linkedLibraryID != nil { doc.name = "\(doc.name) Copy" }
            } else if let id = linkedLibraryID {
                doc.id = id
                if let existing = try library.document(for: id) {
                    doc.createdAt = existing.createdAt
                    doc.isFavorite = existing.isFavorite
                    doc.project = existing.project
                    doc.collection = existing.collection
                    doc.tags = existing.tags
                    doc.notes = palette.notes.isEmpty ? existing.notes : palette.notes
                }
            }
            let saved = try library.save(doc)
            palette = saved
            linkedLibraryID = saved.id
            hasUnsavedChanges = false
            showToast("Saved “\(saved.name)”")
            return true
        } catch {
            alert = AlertItem(title: "Couldn’t save the palette", message: error.localizedDescription)
            return false
        }
    }
}

extension FocusedValues {
    @Entry var workspace: WorkspaceModel?
}
