import SwiftUI
import SwiftData
import ColorEngine
import PrismaticaCore

/// Details for the selected library palette. Edits save immediately.
struct LibraryInspector: View {
    @Bindable var model: WorkspaceModel
    @Environment(AppServices.self) private var services
    @Query private var records: [StoredPalette]

    var body: some View {
        let selection = model.library.selection
        Group {
            if selection.count == 1, let id = selection.first,
               let record = records.first(where: { $0.paletteID == id }) {
                switch Result(catching: { try record.document() }) {
                case .success(let doc):
                    ScrollView { LibraryDetail(model: model, doc: doc).padding(14) }
                case .failure(let error):
                    ContentUnavailableView("Palette Unreadable", systemImage: "exclamationmark.triangle",
                                           description: Text(error.localizedDescription))
                }
            } else if selection.count > 1 {
                ContentUnavailableView {
                    Label("\(selection.count) Palettes Selected", systemImage: "square.stack")
                } actions: {
                    Button("Delete \(selection.count) Palettes…", role: .destructive) {
                        model.library.pendingDeletion = Array(selection)
                    }
                }
            } else {
                ContentUnavailableView("No Palette Selected", systemImage: "books.vertical",
                                       description: Text("Select a palette to see its details. Double-click to open it in the Generator."))
            }
        }
    }
}

private struct LibraryDetail: View {
    @Bindable var model: WorkspaceModel
    let doc: PaletteDocument
    @Environment(AppServices.self) private var services

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SwatchStrip(colors: doc.colors, cornerRadius: 12).frame(height: 110)
            HStack {
                Button {
                    model.replacePalette(with: doc, linkTo: doc.id, actionName: "Open “\(doc.name)”")
                } label: {
                    Label("Open in Generator", systemImage: "swatchpalette")
                }
                .buttonStyle(.borderedProminent)
                Button {
                    model.library.exporting = doc
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
            }
            InspectorSection(title: "Details", systemImage: "info.circle") {
                TextField("Name", text: binding(\.name))
                    .textFieldStyle(.roundedBorder)
                    .font(.headline)
                TextField("Notes", text: binding(\.notes), axis: .vertical)
                    .lineLimit(2...6)
                    .textFieldStyle(.roundedBorder)
                TagEditor(tags: binding(\.tags))
                Toggle(isOn: binding(\.isFavorite)) {
                    Label("Favorite", systemImage: doc.isFavorite ? "star.fill" : "star")
                }
                .toggleStyle(.button)
                SuggestingField(title: "Project", value: optionalBinding(\.project),
                                suggestions: (try? services.library.allProjects()) ?? [])
                SuggestingField(title: "Collection", value: optionalBinding(\.collection),
                                suggestions: (try? services.library.allCollections()) ?? [])
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 2) {
                    GridRow { Text("Created").foregroundStyle(.secondary); Text(doc.createdAt, format: .dateTime.day().month().year().hour().minute()) }
                    GridRow { Text("Modified").foregroundStyle(.secondary); Text(doc.updatedAt, format: .dateTime.day().month().year().hour().minute()) }
                    GridRow { Text("Source").foregroundStyle(.secondary); Text(doc.source.summary) }
                }
                .font(.caption)
            }
            InspectorSection(title: "Colors", systemImage: "swatchpalette") {
                ForEach(doc.swatches) { swatch in
                    HStack(spacing: 8) {
                        ColorDot(color: swatch.color, size: 16)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(swatch.displayName).font(.callout)
                            if let role = swatch.role { Text(role.displayName).font(.caption2).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Button(swatch.color.hex) {
                            Pasteboard.copy(swatch.color, format: .hex)
                            model.showToast("Copied \(swatch.color.hex)")
                        }
                        .buttonStyle(.borderless)
                        .font(.system(.callout, design: .monospaced))
                        .help("Copy \(swatch.color.hex)")
                    }
                }
            }
            InspectorSection(title: "Analysis", systemImage: "chart.bar.xaxis") {
                AnalysisSummary(analysis: PaletteAnalyzer.analyze(doc.colors), colors: doc.colors)
            }
            HStack {
                Button("Find Similar") {
                    model.library.similarTo = doc.id
                }
                Button("Duplicate") {
                    do { _ = try services.library.duplicate(id: doc.id) } catch {
                        model.alert = AlertItem(title: "Couldn’t duplicate", message: error.localizedDescription)
                    }
                }
                Spacer()
                Button("Delete…", role: .destructive) { model.library.pendingDeletion = [doc.id] }
            }
        }
    }

    private func save(_ change: (inout PaletteDocument) -> Void) {
        var copy = doc
        change(&copy)
        do {
            try services.library.save(copy)
            if model.linkedLibraryID == doc.id {
                model.palette.name = copy.name
                model.palette.tags = copy.tags
                model.palette.notes = copy.notes
                model.palette.isFavorite = copy.isFavorite
                model.palette.project = copy.project
                model.palette.collection = copy.collection
            }
        } catch {
            model.alert = AlertItem(title: "Couldn’t save changes", message: error.localizedDescription)
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<PaletteDocument, T>) -> Binding<T> {
        Binding(get: { doc[keyPath: keyPath] }, set: { value in save { $0[keyPath: keyPath] = value } })
    }

    private func optionalBinding(_ keyPath: WritableKeyPath<PaletteDocument, String?>) -> Binding<String> {
        Binding(get: { doc[keyPath: keyPath] ?? "" }, set: { value in
            let trimmed = value.trimmingCharacters(in: .whitespaces)
            save { $0[keyPath: keyPath] = trimmed.isEmpty ? nil : trimmed }
        })
    }
}
