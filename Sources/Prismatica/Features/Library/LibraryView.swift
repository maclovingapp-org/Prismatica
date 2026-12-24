import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import ColorEngine
import PrismaticaCore

struct LibraryView: View {
    @Bindable var model: WorkspaceModel
    @Environment(AppServices.self) private var services
    @Environment(\.undoManager) private var undoManager
    @Query(sort: \StoredPalette.updatedAt, order: .reverse) private var records: [StoredPalette]
    @AppStorage(PreferenceKey.confirmLibraryDelete) private var confirmDelete = true

    private var state: LibraryState { model.library }

    var body: some View {
        @Bindable var state = model.library
        let all = state.documents(from: records)
        let visible = state.filtered(all)
        let actions = self.actions(for: all)
        VStack(spacing: 0) {
            FilterBar(state: state, allDocuments: all)
            Divider()
            Group {
                if all.isEmpty {
                    ContentUnavailableView {
                        Label("No Saved Palettes", systemImage: "books.vertical")
                    } description: {
                        Text("Save palettes from the Generator with ⌘S, or import GPL, ASE, JSON, CSS or text files.")
                    } actions: {
                        Button("Import Palettes…") { state.isImporterPresented = true }
                        Button("Restore Samples") { restoreSamples() }
                    }
                } else if visible.isEmpty {
                    ContentUnavailableView {
                        Label("No Matching Palettes", systemImage: "magnifyingglass")
                    } description: {
                        Text("Try a different search or clear the filters.")
                    } actions: {
                        Button("Clear Search and Filters") {
                            state.searchText = ""
                            state.clearFilters()
                            state.similarTo = nil
                        }
                    }
                } else if state.viewMode == .grid {
                    LibraryGrid(model: model, documents: visible, actions: actions)
                } else {
                    LibraryTable(model: model, documents: visible, actions: actions)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .searchable(text: $state.searchText, placement: .toolbar, prompt: "Name, tag, hex or color")
        .fileImporter(isPresented: $state.isImporterPresented, allowedContentTypes: PaletteFileTypes.importable,
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): importFiles(urls)
            case .failure(let error): model.alert = AlertItem(title: "Couldn’t open files", message: error.localizedDescription)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            importFiles(urls)
            return !urls.isEmpty
        }
        .onChange(of: state.pendingClipboardImport, initial: true) { _, pending in
            if pending {
                state.pendingClipboardImport = false
                importClipboard()
            }
        }
        .confirmationDialog(deleteTitle, isPresented: Binding(get: { !state.pendingDeletion.isEmpty }, set: { if !$0 { state.pendingDeletion = [] } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) { performDelete(state.pendingDeletion) }
            Button("Cancel", role: .cancel) { state.pendingDeletion = [] }
        } message: {
            Text("You can undo this with ⌘Z.")
        }
        .alert("Rename Palette", isPresented: Binding(get: { state.renaming != nil }, set: { if !$0 { state.renaming = nil } })) {
            TextField("Name", text: $state.renameDraft)
            Button("Rename") { commitRename() }
            Button("Cancel", role: .cancel) { state.renaming = nil }
        }
        .sheet(item: $state.exporting) { doc in
            ExportSheet(palette: doc)
        }
    }

    private var deleteTitle: String {
        let n = state.pendingDeletion.count
        return n == 1 ? "Delete this palette?" : "Delete \(n) palettes?"
    }

    private func actions(for all: [PaletteDocument]) -> LibraryActions {
        LibraryActions(
            open: { doc in model.replacePalette(with: doc, linkTo: doc.id, actionName: "Open “\(doc.name)”") },
            duplicate: { doc in
                do {
                    if let copy = try services.library.duplicate(id: doc.id) {
                        state.selection = [copy.id]
                        model.showToast("Duplicated “\(doc.name)”")
                    }
                } catch { model.alert = AlertItem(title: "Couldn’t duplicate", message: error.localizedDescription) }
            },
            rename: { doc in
                state.renameDraft = doc.name
                state.renaming = doc.id
            },
            toggleFavorite: { doc in update(doc.id) { $0.isFavorite.toggle() } },
            setProject: { doc, project in update(doc.id) { $0.project = project } },
            setCollection: { doc, collection in update(doc.id) { $0.collection = collection } },
            similar: { doc in
                state.similarTo = doc.id
                state.clearFilters()
                state.searchText = ""
            },
            export: { doc in state.exporting = doc },
            delete: { ids in
                if confirmDelete { state.pendingDeletion = ids } else { performDelete(ids) }
            },
            projects: Array(Set(all.compactMap(\.project).filter { !$0.isEmpty })).sorted(),
            collections: Array(Set(all.compactMap(\.collection).filter { !$0.isEmpty })).sorted()
        )
    }

    private func update(_ id: UUID, _ change: @escaping (inout PaletteDocument) -> Void) {
        do {
            try services.library.update(id: id, change)
        } catch {
            model.alert = AlertItem(title: "Couldn’t update the palette", message: error.localizedDescription)
        }
    }

    private func commitRename() {
        guard let id = state.renaming else { return }
        let name = state.renameDraft.trimmingCharacters(in: .whitespaces)
        state.renaming = nil
        guard !name.isEmpty else { return }
        update(id) { $0.name = name }
        if model.linkedLibraryID == id { model.palette.name = name }
    }

    private func performDelete(_ ids: [UUID]) {
        state.pendingDeletion = []
        do {
            let removed = try services.library.delete(ids: ids)
            state.selection.subtract(ids)
            if let similar = state.similarTo, ids.contains(similar) { state.similarTo = nil }
            if let linked = model.linkedLibraryID, ids.contains(linked) { model.linkedLibraryID = nil; model.hasUnsavedChanges = true }
            registerUndoDelete(removed)
            model.showToast(removed.count == 1 ? "Deleted “\(removed[0].name)”" : "Deleted \(removed.count) palettes")
        } catch {
            model.alert = AlertItem(title: "Couldn’t delete", message: error.localizedDescription)
        }
    }

    private func registerUndoDelete(_ removed: [PaletteDocument]) {
        guard let undoManager, !removed.isEmpty else { return }
        let library = services.library
        undoManager.registerUndo(withTarget: library) { lib in
            do {
                try lib.restore(removed)
            } catch {
                appLog.error("Undo delete failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        undoManager.setActionName(removed.count == 1 ? "Delete Palette" : "Delete Palettes")
    }

    private func restoreSamples() {
        do { try services.library.restoreSamples() } catch {
            model.alert = AlertItem(title: "Couldn’t restore samples", message: error.localizedDescription)
        }
    }

    private func importFiles(_ urls: [URL]) {
        PaletteImportCoordinator.importFiles(urls, into: services.library, model: model)
    }

    private func importClipboard() {
        PaletteImportCoordinator.importClipboard(into: services.library, model: model)
    }
}

/// Shared import flow for the open panel, drag-and-drop, the clipboard and
/// palette links. Reports successes with a toast and failures with the
/// importer's specific messages.
enum PaletteImportCoordinator {
    static func importFiles(_ urls: [URL], into library: PaletteLibrary, model: WorkspaceModel) {
        var imported = 0
        var failures: [String] = []
        for url in urls {
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            do {
                let palettes = try PaletteImporter.importPalettes(contentsOf: url)
                for palette in palettes { try library.save(palette) }
                imported += palettes.count
            } catch {
                failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        finish(imported: imported, failures: failures, model: model)
    }

    static func importClipboard(into library: PaletteLibrary, model: WorkspaceModel) {
        guard let text = Pasteboard.string(), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            model.alert = AlertItem(title: "Nothing to import", message: "The clipboard doesn’t contain text. Copy a Coolors-style link, CSS variables, JSON, or a list of hex codes and try again.")
            return
        }
        do {
            let palettes = try PaletteImporter.importText(text, suggestedName: "Clipboard Palette")
            for palette in palettes { try library.save(palette) }
            finish(imported: palettes.count, failures: [], model: model)
        } catch {
            finish(imported: 0, failures: [error.localizedDescription], model: model)
        }
    }

    private static func finish(imported: Int, failures: [String], model: WorkspaceModel) {
        if imported > 0 {
            model.showToast("Imported \(imported) palette\(imported == 1 ? "" : "s")")
            model.library.sort = .updated
        }
        if !failures.isEmpty {
            model.alert = AlertItem(title: imported > 0 ? "Some items couldn’t be imported" : "Import failed",
                                    message: failures.joined(separator: "\n"))
        }
    }
}

enum PaletteFileTypes {
    static var importable: [UTType] {
        var types: [UTType] = [.json, .plainText, .text, .utf8PlainText, .url]
        for ext in ["gpl", "ase", "css", "txt"] {
            if let t = UTType(filenameExtension: ext) { types.append(t) }
        }
        return types
    }
}

/// Callbacks shared by grid and list presentations.
struct LibraryActions {
    let open: (PaletteDocument) -> Void
    let duplicate: (PaletteDocument) -> Void
    let rename: (PaletteDocument) -> Void
    let toggleFavorite: (PaletteDocument) -> Void
    let setProject: (PaletteDocument, String?) -> Void
    let setCollection: (PaletteDocument, String?) -> Void
    let similar: (PaletteDocument) -> Void
    let export: (PaletteDocument) -> Void
    let delete: ([UUID]) -> Void
    let projects: [String]
    let collections: [String]
}

struct LibraryItemMenu: View {
    let doc: PaletteDocument
    let actions: LibraryActions
    let selection: Set<UUID>
    @State private var newProject = ""

    var body: some View {
        Button("Open in Generator") { actions.open(doc) }
        Button("Find Similar Palettes") { actions.similar(doc) }
        Divider()
        Button(doc.isFavorite ? "Remove from Favorites" : "Add to Favorites") { actions.toggleFavorite(doc) }
        Button("Rename…") { actions.rename(doc) }
        Button("Duplicate") { actions.duplicate(doc) }
        Menu("Move to Project") {
            Button("None") { actions.setProject(doc, nil) }
            if !actions.projects.isEmpty { Divider() }
            ForEach(actions.projects, id: \.self) { p in Button(p) { actions.setProject(doc, p) } }
            Divider()
            Button("New Project from Palette Name") { actions.setProject(doc, doc.name) }
        }
        Menu("Add to Collection") {
            Button("None") { actions.setCollection(doc, nil) }
            if !actions.collections.isEmpty { Divider() }
            ForEach(actions.collections, id: \.self) { c in Button(c) { actions.setCollection(doc, c) } }
            Divider()
            Button("New Collection from Palette Name") { actions.setCollection(doc, doc.name) }
        }
        Button("Export…") { actions.export(doc) }
        Divider()
        let ids = selection.contains(doc.id) ? Array(selection) : [doc.id]
        Button(ids.count > 1 ? "Delete \(ids.count) Palettes…" : "Delete…", role: .destructive) { actions.delete(ids) }
    }
}

// MARK: - Grid

struct LibraryGrid: View {
    @Bindable var model: WorkspaceModel
    let documents: [PaletteDocument]
    let actions: LibraryActions

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210, maximum: 320), spacing: 16)], spacing: 16) {
                ForEach(documents) { doc in
                    LibraryCard(doc: doc, isSelected: model.library.selection.contains(doc.id))
                        // Single click selects on mouse-up with no wait; the
                        // double click is recognized alongside it (a
                        // count-2 tap declared first would delay every
                        // single click by the double-click interval).
                        .simultaneousGesture(TapGesture(count: 2).onEnded { actions.open(doc) })
                        .onTapGesture {
                            if NSEvent.modifierFlags.contains(.command) {
                                if model.library.selection.contains(doc.id) { model.library.selection.remove(doc.id) } else { model.library.selection.insert(doc.id) }
                            } else {
                                model.library.selection = [doc.id]
                            }
                        }
                        .contextMenu { LibraryItemMenu(doc: doc, actions: actions, selection: model.library.selection) }
                        .draggable(doc.colors.map(\.hex).joined(separator: " "))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction(named: "Open in Generator") { actions.open(doc) }
                        .accessibilityAction(named: "Delete") { actions.delete([doc.id]) }
                }
            }
            .padding(20)
        }
        .onDeleteCommand { if !model.library.selection.isEmpty { actions.delete(Array(model.library.selection)) } }
    }
}

struct LibraryCard: View {
    let doc: PaletteDocument
    let isSelected: Bool
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SwatchStrip(colors: doc.colors, cornerRadius: 10)
                .frame(height: 96)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(doc.name).font(.headline).lineLimit(1)
                if doc.isFavorite {
                    Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow).accessibilityLabel("Favorite")
                }
                Spacer(minLength: 0)
                Text("\(doc.swatches.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .accessibilityLabel("\(doc.swatches.count) colors")
            }
            HStack(spacing: 4) {
                if doc.isSample {
                    Text("SAMPLE").font(.system(size: 9, weight: .bold)).kerning(0.6)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(Capsule().strokeBorder(.secondary, lineWidth: 0.8))
                        .foregroundStyle(.secondary)
                }
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.14) : (hovering ? Color.primary.opacity(0.04) : .clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2)
        )
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onHover { hovering = $0 }
        .animation(Motion.animation(.hover, reduceMotion: reduceMotion), value: hovering)
        .animation(Motion.animation(.selection, reduceMotion: reduceMotion), value: isSelected)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(doc.name), \(doc.swatches.count) colors\(doc.isSample ? ", sample" : "")\(doc.isFavorite ? ", favorite" : "")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var subtitle: String {
        var parts: [String] = []
        if let project = doc.project { parts.append(project) }
        let tags = doc.tags.filter { $0 != "Sample" }
        if !tags.isEmpty { parts.append(tags.prefix(3).joined(separator: ", ")) }
        if parts.isEmpty { parts.append(doc.updatedAt.formatted(date: .abbreviated, time: .omitted)) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - List

struct LibraryTable: View {
    @Bindable var model: WorkspaceModel
    let documents: [PaletteDocument]
    let actions: LibraryActions

    var body: some View {
        @Bindable var library = model.library
        Table(documents, selection: $library.selection) {
            TableColumn("Palette") { doc in
                SwatchStrip(colors: doc.colors, cornerRadius: 4).frame(width: 120, height: 20)
            }
            .width(min: 90, ideal: 130, max: 180)
            TableColumn("Name") { doc in
                HStack(spacing: 4) {
                    Text(doc.name)
                    if doc.isFavorite { Image(systemName: "star.fill").foregroundStyle(.yellow).imageScale(.small).accessibilityLabel("Favorite") }
                    if doc.isSample { Text("Sample").font(.caption2).foregroundStyle(.secondary) }
                }
            }
            TableColumn("Colors") { doc in Text("\(doc.swatches.count)").monospacedDigit() }
                .width(56)
            TableColumn("Tags") { doc in Text(doc.tags.joined(separator: ", ")).foregroundStyle(.secondary) }
            TableColumn("Project") { doc in Text(doc.project ?? "—").foregroundStyle(.secondary) }
            TableColumn("Modified") { doc in Text(doc.updatedAt, format: .dateTime.day().month().year()).foregroundStyle(.secondary) }
                .width(min: 90, ideal: 110)
        }
        .contextMenu(forSelectionType: UUID.self) { ids in
            if let id = ids.first, let doc = documents.first(where: { $0.id == id }) {
                LibraryItemMenu(doc: doc, actions: actions, selection: ids)
            }
        } primaryAction: { ids in
            if let id = ids.first, let doc = documents.first(where: { $0.id == id }) { actions.open(doc) }
        }
        .onDeleteCommand { if !model.library.selection.isEmpty { actions.delete(Array(model.library.selection)) } }
    }
}

// MARK: - Filters

struct FilterBar: View {
    @Bindable var state: LibraryState
    let allDocuments: [PaletteDocument]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if let similar = state.similarTo, let ref = allDocuments.first(where: { $0.id == similar }) {
                    HStack(spacing: 6) {
                        Image(systemName: "circle.grid.cross")
                        Text("Similar to “\(ref.name)”")
                        Button {
                            state.similarTo = nil
                        } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Stop showing similar palettes")
                    }
                    .font(.callout)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                    Divider().frame(height: 18)
                }
                Toggle(isOn: $state.favoritesOnly) { Label("Favorites", systemImage: "star") }
                    .toggleStyle(.button)
                ForEach(HueFamily.allCases) { family in
                    Toggle(isOn: Binding(get: { state.hueFilter.contains(family) }, set: { on in
                        if on { state.hueFilter.insert(family) } else { state.hueFilter.remove(family) }
                    })) {
                        HStack(spacing: 4) {
                            ColorDot(color: family.representative, size: 10)
                            Text(family.displayName)
                        }
                    }
                    .toggleStyle(.button)
                    .help("Show palettes containing \(family.displayName.lowercased()) colors")
                }
                Divider().frame(height: 18)
                filterMenu("Tag", selection: $state.tagFilter, values: Array(Set(allDocuments.flatMap(\.tags))).sorted())
                filterMenu("Project", selection: $state.projectFilter, values: Array(Set(allDocuments.compactMap(\.project))).sorted())
                filterMenu("Collection", selection: $state.collectionFilter, values: Array(Set(allDocuments.compactMap(\.collection))).sorted())
                Menu {
                    Picker("Date", selection: $state.dateFilter) {
                        ForEach(LibraryDateFilter.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Text(state.dateFilter == .any ? "Date" : "Date: \(state.dateFilter.title)")
                }
                .fixedSize()
                if state.hasActiveFilters {
                    Button("Clear Filters") { state.clearFilters() }
                }
            }
            .controlSize(.small)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private func filterMenu(_ title: String, selection: Binding<String?>, values: [String]) -> some View {
        Menu {
            Button("Any \(title)") { selection.wrappedValue = nil }
            if !values.isEmpty { Divider() }
            ForEach(values, id: \.self) { v in
                Button(v) { selection.wrappedValue = v }
            }
        } label: {
            Text(selection.wrappedValue.map { "\(title): \($0)" } ?? title)
        }
        .fixedSize()
        .disabled(values.isEmpty)
    }
}

struct LibraryToolbar: ToolbarContent {
    @Bindable var state: LibraryState

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Picker("View", selection: $state.viewMode) {
                Label("Grid", systemImage: "square.grid.2x2").tag(LibraryViewMode.grid)
                Label("List", systemImage: "list.bullet").tag(LibraryViewMode.list)
            }
            .pickerStyle(.segmented)
            .help("Grid or list view")

            Menu {
                Picker("Sort By", selection: $state.sort) {
                    ForEach(LibrarySort.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                Toggle("Reverse Order", isOn: $state.ascending)
            } label: {
                Label("Sort", systemImage: "arrow.up.arrow.down")
            }
            .help("Sort palettes")
        }
        ToolbarSpacer(.fixed)
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                state.isImporterPresented = true
            } label: {
                Label("Import", systemImage: "square.and.arrow.down.on.square")
            }
            .help("Import GPL, ASE, JSON, CSS, text or Coolors-style links (⇧⌘I)")
            Button {
                state.pendingClipboardImport = true
            } label: {
                Label("Paste Palette", systemImage: "doc.on.clipboard")
            }
            .help("Import a palette from the clipboard")
        }
    }
}
