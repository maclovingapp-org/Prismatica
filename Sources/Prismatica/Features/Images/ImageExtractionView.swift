import SwiftUI
import UniformTypeIdentifiers
import ColorEngine
import PrismaticaCore

struct ImageExtractionView: View {
    @Bindable var model: WorkspaceModel
    @Environment(AppServices.self) private var services
    @State private var isDropTargeted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var images: ImageExtractionModel { model.images }

    var body: some View {
        @Bindable var images = model.images
        Group {
            if let image = images.image {
                VStack(spacing: 0) {
                    ImageStage(images: images, image: image)
                        .padding(20)
                    Divider()
                    ExtractedPaletteBar(images: images) {
                        if let doc = images.makeDocument() {
                            model.replacePalette(with: doc, linkTo: nil, actionName: "Use Image Palette")
                        }
                    } save: {
                        guard let doc = images.makeDocument() else { return }
                        do {
                            try services.library.save(doc)
                            model.showToast("Saved “\(doc.name)” to Library")
                        } catch {
                            model.alert = AlertItem(title: "Couldn’t save", message: error.localizedDescription)
                        }
                    }
                }
            } else {
                DropZone(isTargeted: isDropTargeted, isLoading: images.isLoading) {
                    images.isOpenPanelRequested = true
                } paste: {
                    pasteImage()
                }
            }
        }
        .overlay(alignment: .top) {
            // Persistent container + scoped animation outside the
            // conditional, so the error capsule's glass materializes in and
            // dissolves out instead of popping.
            GlassEffectContainer {
                if let error = images.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .glassEffect(.regular, in: .capsule)
                        .glassEffectTransition(.materialize)
                }
            }
            .padding(.top, 12)
            .animation(Motion.animation(.glass, reduceMotion: reduceMotion), value: images.errorMessage)
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            images.load(url: url)
            return true
        } isTargeted: { isDropTargeted = $0 }
        .onPasteCommand(of: [.image, .png, .tiff, .jpeg, .fileURL]) { _ in pasteImage() }
        .fileImporter(isPresented: $images.isOpenPanelRequested, allowedContentTypes: [.image]) { result in
            switch result {
            case .success(let url):
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) {
                    images.load(data: data, name: url.lastPathComponent)
                } else {
                    images.errorMessage = "“\(url.lastPathComponent)” couldn’t be read."
                }
            case .failure(let error):
                images.errorMessage = error.localizedDescription
            }
        }
    }

    private func pasteImage() {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], let url = urls.first {
            images.load(url: url)
        } else if let image = Pasteboard.image() {
            images.load(nsImage: image, name: "Pasted Image")
        } else {
            images.errorMessage = "The clipboard doesn’t contain an image."
        }
    }
}

private struct DropZone: View {
    let isTargeted: Bool
    let isLoading: Bool
    let open: () -> Void
    let paste: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 18) {
            if isLoading {
                ProgressView("Decoding image…")
            } else {
                Image(systemName: "photo.badge.plus")
                    .font(.system(size: 54, weight: .light))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text("Extract a Palette from an Image").font(.title2.weight(.semibold))
                Text("Drop a PNG, JPEG, HEIC, TIFF or other image here, paste one with ⌘V, or choose a file. Everything is analyzed on this Mac.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 420)
                HStack {
                    Button("Choose Image…", action: open).buttonStyle(.borderedProminent)
                    Button("Paste Image", action: paste)
                }
                .controlSize(.large)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(isTargeted ? Color.accentColor : Color.secondary.opacity(0.35),
                              style: StrokeStyle(lineWidth: isTargeted ? 3 : 1.5, dash: [8, 6]))
                .padding(28)
                .animation(Motion.animation(.hover, reduceMotion: reduceMotion), value: isTargeted)
        )
    }
}

/// The image with extracted and user markers overlaid.
private struct ImageStage: View {
    @Bindable var images: ImageExtractionModel
    let image: LoadedImage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let aspect = CGFloat(image.displayImage.width) / CGFloat(max(1, image.displayImage.height))
            let fit = fitted(size: proxy.size, aspect: aspect)
            ZStack(alignment: .topLeading) {
                Image(decorative: image.displayImage, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: fit.width, height: fit.height)
                    .background(CheckerboardBackground())
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                    .onTapGesture(coordinateSpace: .local) { location in
                        images.addMarker(x: location.x / fit.width, y: location.y / fit.height)
                    }
                    .accessibilityLabel("Image \(image.name). Click to add a sample marker.")
                if let result = images.result {
                    ForEach(result.colors.filter { $0.position != nil && $0.id < 10_000 }) { extracted in
                        if let p = extracted.position {
                            ExtractedMarker(color: extracted.color)
                                .position(x: p.x * fit.width, y: p.y * fit.height)
                                .contextMenu {
                                    Button("Exclude This Color") { images.exclude(extracted.color) }
                                    Button("Copy \(extracted.color.hex)") { Pasteboard.copy(extracted.color.hex) }
                                }
                                .help("\(extracted.color.hex) · \(String(format: "%.1f%%", extracted.population * 100)) of image")
                        }
                    }
                }
                ForEach(images.markers) { marker in
                    UserMarker(color: marker.color, isSelected: images.selectedMarkerID == marker.id)
                        .position(x: marker.x * fit.width, y: marker.y * fit.height)
                        .gesture(
                            DragGesture(coordinateSpace: .named("stage"))
                                .onChanged { value in
                                    images.selectedMarkerID = marker.id
                                    images.moveMarker(marker.id, x: value.location.x / fit.width, y: value.location.y / fit.height)
                                }
                        )
                        .onTapGesture { images.selectedMarkerID = marker.id }
                        .contextMenu {
                            Button("Delete Marker", role: .destructive) { images.deleteMarker(marker.id) }
                            Button("Copy \(marker.color.hex)") { Pasteboard.copy(marker.color.hex) }
                        }
                        .help("Your sample \(marker.color.hex) — drag to move, right-click to delete")
                        .accessibilityLabel("Sample marker \(marker.color.hex)")
                        .accessibilityAction(named: "Delete") { images.deleteMarker(marker.id) }
                }
            }
            .frame(width: fit.width, height: fit.height)
            .coordinateSpace(.named("stage"))
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            .overlay(alignment: .topTrailing) {
                GlassEffectContainer {
                    if images.isExtracting {
                        ProgressView().controlSize(.small).padding(10)
                            .glassEffect(.regular, in: .circle)
                            .glassEffectTransition(.materialize)
                            .accessibilityLabel("Extracting colors")
                    }
                }
                .padding(8)
                .animation(Motion.animation(.glass, reduceMotion: reduceMotion), value: images.isExtracting)
            }
        }
        .onDeleteCommand {
            if let id = images.selectedMarkerID { images.deleteMarker(id) }
        }
    }

    private func fitted(size: CGSize, aspect: CGFloat) -> CGSize {
        guard size.width > 0, size.height > 0 else { return .zero }
        if size.width / size.height > aspect {
            return CGSize(width: size.height * aspect, height: size.height)
        }
        return CGSize(width: size.width, height: size.width / aspect)
    }
}

private struct ExtractedMarker: View {
    let color: ColorValue

    var body: some View {
        Circle()
            .fill(color.swiftUIColor)
            .frame(width: 18, height: 18)
            .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
            .overlay(Circle().strokeBorder(.black.opacity(0.35), lineWidth: 0.5).padding(-1.5))
            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
    }
}

private struct UserMarker: View {
    let color: ColorValue
    let isSelected: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().fill(color.swiftUIColor).frame(width: 24, height: 24)
            Circle().strokeBorder(.white, lineWidth: 3).frame(width: 24, height: 24)
            Image(systemName: "pin.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(color.foreground)
        }
        .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: isSelected ? 2.5 : 0).padding(-4)
            .animation(Motion.animation(.selection, reduceMotion: reduceMotion), value: isSelected))
        .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
        .contentShape(Circle().inset(by: -6))
    }
}

struct CheckerboardBackground: View {
    var body: some View {
        Canvas { context, size in
            let s: CGFloat = 10
            for row in 0..<Int(size.height / s + 1) {
                for col in 0..<Int(size.width / s + 1) where (row + col) % 2 == 0 {
                    context.fill(Path(CGRect(x: CGFloat(col) * s, y: CGFloat(row) * s, width: s, height: s)), with: .color(.gray.opacity(0.18)))
                }
            }
        }
    }
}

/// Selected palette, candidate clusters and actions.
private struct ExtractedPaletteBar: View {
    @Bindable var images: ImageExtractionModel
    let use: () -> Void
    let save: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Stepper(value: $images.options.count, in: ExtractionOptions.minimumCount...ExtractionOptions.maximumCount) {
                    Text("\(images.options.count) colors").monospacedDigit()
                }
                .fixedSize()
                Spacer()
                if !images.excluded.isEmpty {
                    Button("Restore \(images.excluded.count) Excluded") { images.resetExclusions() }
                }
                Button("Save to Library", action: save).disabled(images.palette.isEmpty)
                Button("Use in Generator", action: use)
                    .buttonStyle(.borderedProminent)
                    .disabled(images.palette.isEmpty)
            }
            HStack(spacing: 6) {
                ForEach(images.result?.colors ?? []) { extracted in
                    ExtractedChip(images: images, extracted: extracted)
                }
            }
            if let candidates = images.result?.candidates, !candidates.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Candidates — click to pin").font(.caption).foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 3) {
                            ForEach(candidates) { c in
                                Button {
                                    images.include(c)
                                } label: {
                                    Rectangle().fill(c.color.swiftUIColor)
                                        .frame(width: max(14, 60 * sqrt(c.population) + 10), height: 22)
                                        .clipShape(RoundedRectangle(cornerRadius: 3))
                                }
                                .buttonStyle(.plain)
                                .help("\(c.color.hex) · \(String(format: "%.1f%%", c.population * 100))")
                                .accessibilityLabel("Pin \(c.color.hex)")
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
    }
}

/// One extracted color with pin/unpin and remove controls (on hover, and in
/// the context menu so hover is never the only way).
private struct ExtractedChip: View {
    @Bindable var images: ImageExtractionModel
    let extracted: ExtractedColor
    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isPinned: Bool { images.isPinned(extracted) }
    private var foreground: Color { extracted.color.foreground }

    var body: some View {
        VStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(extracted.color.swiftUIColor)
                .frame(height: 54)
                .overlay(alignment: .topTrailing) {
                    HStack(spacing: 2) {
                        if isHovering {
                            chipButton(symbol: "xmark", label: "Remove \(extracted.color.hex)") {
                                images.remove(extracted)
                            }
                        }
                        if isHovering || isPinned {
                            chipButton(symbol: isPinned ? "pin.fill" : "pin",
                                       label: isPinned ? "Unpin \(extracted.color.hex)" : "Pin \(extracted.color.hex)") {
                                images.togglePin(extracted)
                            }
                            .disabled(!images.canPin(extracted))
                        }
                    }
                    .padding(3)
                }
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
            Text(extracted.color.hex).font(.caption.monospaced())
        }
        .onHover { isHovering = $0 }
        // Scoped implicit animation: the hover buttons fade in on hover and
        // the pin glyph swaps when pin state changes from the menu too.
        .animation(Motion.animation(.hover, reduceMotion: reduceMotion), value: isHovering)
        .animation(Motion.animation(.hover, reduceMotion: reduceMotion), value: isPinned)
        .contextMenu {
            Button(isPinned ? "Unpin" : "Pin") { images.togglePin(extracted) }
                .disabled(!images.canPin(extracted))
            Button("Remove") { images.remove(extracted) }
            Divider()
            Button("Copy \(extracted.color.hex)") { Pasteboard.copy(extracted.color.hex) }
        }
        .help(helpText)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(extracted.color.hex)\(isPinned ? ", pinned" : "")")
        .accessibilityAction(named: isPinned ? "Unpin" : "Pin") { images.togglePin(extracted) }
        .accessibilityAction(named: "Remove") { images.remove(extracted) }
    }

    private var helpText: String {
        if isPinned { return "Pinned \(extracted.color.hex) — click the pin to unpin" }
        if extracted.position == nil { return "\(extracted.color.hex) — filled in between extracted colors" }
        return String(format: "%@ · %.1f%% of the image — pin to keep it, × to remove", extracted.color.hex, extracted.population * 100)
    }

    private func chipButton(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(foreground)
                .frame(width: 20, height: 20)
                .background(Circle().fill(foreground.opacity(0.14)))
                .contentShape(Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.pressFeedback)
        .help(label)
        .accessibilityLabel(label)
    }
}

struct ImagesToolbar: ToolbarContent {
    @Bindable var images: ImageExtractionModel

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                images.isOpenPanelRequested = true
            } label: {
                Label("Open Image", systemImage: "folder")
            }
            .help("Choose an image (⌘O)")
            Button {
                if let image = Pasteboard.image() { images.load(nsImage: image, name: "Pasted Image") } else {
                    images.errorMessage = "The clipboard doesn’t contain an image."
                }
            } label: {
                Label("Paste Image", systemImage: "doc.on.clipboard")
            }
            .help("Paste an image from the clipboard")
            Button {
                images.clear()
            } label: {
                Label("Clear Image", systemImage: "xmark.circle")
            }
            .disabled(images.image == nil)
            .help("Remove the current image")
        }
    }
}

struct ImageInspector: View {
    @Bindable var model: WorkspaceModel
    @Bindable var images: ImageExtractionModel

    var body: some View {
        Form {
            Section("Extraction") {
                sliderRow("Background suppression", value: $images.options.backgroundSuppression, range: 0...1,
                          help: "Damp very large regions so small accents survive")
                sliderRow("Separation", value: $images.options.separationPreference, range: 0...1,
                          help: "Prefer distinct colors over area coverage")
                sliderRow("Chroma", value: $images.options.chromaAdjustment, range: -1...1, help: "Soften or intensify the result")
                sliderRow("Contrast", value: $images.options.contrastAdjustment, range: 0...1, help: "Stretch lightness around the mean")
                Toggle("Keep Display P3 colors", isOn: Binding(get: { images.options.gamut == .displayP3 },
                                                              set: { images.options.gamut = $0 ? .displayP3 : .sRGB }))
            }
            Section("Sampling") {
                Picker("Saliency", selection: $images.sampling.saliency) {
                    ForEach(SaliencyMode.allCases) { Text($0.displayName).tag($0) }
                }
                if images.sampling.saliency != .off {
                    sliderRow("Saliency strength", value: $images.sampling.saliencyStrength, range: 0...1,
                              help: "How strongly salient regions outweigh their area")
                }
                ColorPicker("Transparency backdrop", selection: Binding(
                    get: { images.sampling.backdrop.swiftUIColor },
                    set: { if let c = ColorValue(swiftUIColor: $0) { images.sampling.backdrop = c.with(alpha: 1) } }
                ), supportsOpacity: false)
                .help("Semi-transparent pixels are composited over this color")
            }
            if !images.markers.isEmpty {
                Section("Your Samples") {
                    ForEach(images.markers) { marker in
                        HStack {
                            ColorDot(color: marker.color, size: 14)
                            Text(marker.color.hex).font(.system(.callout, design: .monospaced))
                            Spacer()
                            Button(role: .destructive) { images.deleteMarker(marker.id) } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Delete sample \(marker.color.hex)")
                        }
                    }
                }
            }
            if let image = images.image {
                Section("Details") {
                    LabeledContent("Image", value: image.name)
                    LabeledContent("Size", value: "\(image.pixelWidth) × \(image.pixelHeight)")
                    LabeledContent("Samples", value: "\(images.sampleCount)")
                    LabeledContent("Clusters", value: "\(images.result?.candidates.count ?? 0)")
                    if let d = images.lastDuration {
                        LabeledContent("Analysis time", value: d.formatted(.units(allowed: [.milliseconds], width: .abbreviated)))
                    }
                    Text("Clicking the image adds a pinned sample. Drag markers to move them.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, help: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.callout)
            Slider(value: value, in: range) { Text(title) }
                .labelsHidden()
        }
        .help(help)
    }
}
