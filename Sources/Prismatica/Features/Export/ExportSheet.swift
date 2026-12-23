import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ColorEngine
import PrismaticaCore

/// Export with a live preview. Rendering runs off the main actor and is
/// cancelled whenever the format or options change.
struct ExportSheet: View {
    let palette: PaletteDocument
    @Environment(\.dismiss) private var dismiss
    @AppStorage(PreferenceKey.exportFormat) private var format: ExportFormat = .cssVariables
    @AppStorage(PreferenceKey.exportIncludeNames) private var includeNames = true
    @AppStorage(PreferenceKey.exportIncludeValues) private var includeValues = true
    @AppStorage(PreferenceKey.exportColorSpace) private var colorSpace: RGBSpace = .sRGB
    @AppStorage(PreferenceKey.exportIncludeAccessibility) private var includeAccessibility = false
    @State private var orientation: ExportOrientation = .horizontal
    @State private var width = 1600
    @State private var height = 900
    @State private var scale = 2
    @State private var tokenPrefix = "color"
    @State private var valueFormat: ColorFormat = .hex
    @State private var artifact: ExportArtifact?
    @State private var previewImage: NSImage?
    @State private var error: String?
    @State private var isRendering = false
    @State private var shareURL: URL?
    @State private var status: String?
    @FocusState private var isFormatListFocused: Bool

    private var options: ExportOptions {
        var o = ExportOptions()
        o.includeNames = includeNames
        o.includeValues = includeValues
        o.orientation = orientation
        o.width = width
        o.height = height
        o.imageScale = scale
        o.includeAccessibility = includeAccessibility
        o.colorSpace = format.supportsDisplayP3 ? colorSpace : .sRGB
        o.tokenPrefix = tokenPrefix
        o.valueFormat = valueFormat
        return o
    }

    private var renderKey: String { "\(format.rawValue)|\(options.hashValue)" }

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { format }, set: { if let f = $0 { format = f } })) {
                ForEach(ExportCategory.allCases) { category in
                    Section(category.displayName) {
                        ForEach(category.formats) { f in
                            Label(f.displayName, systemImage: f.symbolName).tag(f)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 280)
            // Start keyboard focus on the format list, not the token field.
            .focused($isFormatListFocused)
            .onAppear { isFormatListFocused = true }
        } detail: {
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 0) {
                    preview
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Divider()
                    optionsForm
                        .frame(width: 280)
                }
                Divider()
                footer
            }
        }
        .frame(minWidth: 900, idealWidth: 1040, minHeight: 580, idealHeight: 660)
        .task(id: renderKey) { await render() }
    }

    // MARK: Preview

    @ViewBuilder
    private var preview: some View {
        ZStack {
            if let error {
                ContentUnavailableView("Export Failed", systemImage: "exclamationmark.triangle", description: Text(error))
            } else if let previewImage, format.isImage {
                Image(nsImage: previewImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
                    .padding(28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(CheckerboardBackground())
                .accessibilityLabel("Preview of \(format.displayName)")
            } else if let text = artifact?.text {
                VStack(spacing: 0) {
                    if format == .svg, let previewImage {
                        Image(nsImage: previewImage).resizable().aspectRatio(contentMode: .fit).frame(maxHeight: 140).padding(12)
                        Divider()
                    }
                    ScrollView([.vertical, .horizontal]) {
                        Text(text)
                            .font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                    }
                    // Two-axis scroll views center small content; code reads from the top.
                    .defaultScrollAnchor(.topLeading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color(nsColor: .textBackgroundColor))
            } else if let artifact {
                ContentUnavailableView("\(format.displayName)", systemImage: format.symbolName,
                                       description: Text("\(ByteCountFormatter.string(fromByteCount: Int64(artifact.data.count), countStyle: .file)) binary file. Save or share it to use it."))
            }
            if isRendering {
                ProgressView().controlSize(.large)
            }
        }
    }

    // MARK: Options

    private var optionsForm: some View {
        Form {
            Section("Content") {
                Toggle("Names", isOn: $includeNames)
                Toggle("Values", isOn: $includeValues)
                Toggle("Accessibility summary", isOn: $includeAccessibility)
                    .disabled(![.png, .pdf, .svg, .jsonTokens].contains(format))
                if format.isImage || format == .svg {
                    Picker("Value labels", selection: $valueFormat) {
                        ForEach(ColorFormat.allCases) { Text($0.displayName).tag($0) }
                    }
                }
                if [.cssVariables, .cssClasses, .cssOKLCH, .jsonTokens, .tailwind].contains(format) {
                    TextField("Token prefix", text: $tokenPrefix)
                }
            }
            Section("Color Space") {
                Picker("Values", selection: $colorSpace) {
                    Text("sRGB (portable)").tag(RGBSpace.sRGB)
                    Text("Display P3").tag(RGBSpace.displayP3)
                }
                .disabled(!format.supportsDisplayP3)
                Text(colorSpaceNote).font(.caption).foregroundStyle(.secondary)
            }
            if format.isImage || format == .svg {
                Section("Layout") {
                    Picker("Orientation", selection: $orientation) {
                        ForEach(ExportOrientation.allCases) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Stepper(value: $width, in: 320...6000, step: 100) { LabeledContent("Width", value: "\(width)") }
                    Stepper(value: $height, in: 200...6000, step: 100) { LabeledContent("Height", value: "\(height)") }
                    if format == .png {
                        Picker("Scale", selection: $scale) {
                            Text("1×").tag(1); Text("2×").tag(2); Text("3×").tag(3)
                        }
                        .pickerStyle(.segmented)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var colorSpaceNote: String {
        if !format.supportsDisplayP3 { return "\(format.displayName) stores sRGB values; wide-gamut colors are gamut-mapped." }
        if colorSpace == .displayP3 { return "Display P3 values are written where the format supports them, with sRGB fallbacks." }
        return palette.containsWideGamut ? "This palette has wide-gamut colors; they will be gamut-mapped to sRGB." : "All values are sRGB."
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 10) {
            if let status {
                Label(status, systemImage: "checkmark.circle").font(.callout).foregroundStyle(.secondary)
            } else {
                Text("\(palette.name) · \(palette.swatches.count) colors · order preserved")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if let text = artifact?.text {
                Button("Copy") {
                    Pasteboard.copy(text)
                    status = "Copied to clipboard"
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            }
            if let shareURL {
                ShareLink(item: shareURL) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
            Button("Save…", action: save)
                .disabled(artifact == nil)
                .keyboardShortcut("s")
            Button("Done") { dismiss() }
                .keyboardShortcut(.defaultAction)
        }
        .padding(14)
    }

    // MARK: Work

    private func render() async {
        isRendering = true
        error = nil
        status = nil
        do {
            let result = try await ExportService.export(palette, format: format, options: options)
            try Task.checkCancellation()
            artifact = result
            if format == .png || format == .pdf {
                previewImage = NSImage(data: result.data)
            } else if format == .svg {
                var previewOptions = options
                previewOptions.imageScale = 1
                let png = try await ExportService.export(palette, format: .png, options: previewOptions)
                previewImage = NSImage(data: png.data)
            } else {
                previewImage = nil
            }
            shareURL = writeTemporary(result)
        } catch is CancellationError {
            return
        } catch {
            self.error = error.localizedDescription
            artifact = nil
        }
        isRendering = false
    }

    private func writeTemporary(_ artifact: ExportArtifact) -> URL? {
        let dir = FileManager.default.temporaryDirectory.appending(path: "Prismatica Exports", directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appending(path: artifact.suggestedFilename)
            try artifact.data.write(to: url, options: .atomic)
            return url
        } catch {
            appLog.error("Couldn’t stage export for sharing: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func save() {
        guard let artifact else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = artifact.suggestedFilename
        if let type = UTType(artifact.utTypeIdentifier) ?? UTType(filenameExtension: artifact.fileExtension) {
            panel.allowedContentTypes = [type]
        }
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try artifact.data.write(to: url, options: .atomic)
                status = "Saved \(url.lastPathComponent)"
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

