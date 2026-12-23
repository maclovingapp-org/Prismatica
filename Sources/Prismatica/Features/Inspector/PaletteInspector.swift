import SwiftUI
import ColorEngine
import PrismaticaCore

struct PaletteInspector: View {
    @Bindable var model: WorkspaceModel
    @Environment(AppServices.self) private var services
    @State private var tagText = ""

    var body: some View {
        let analysis = PaletteAnalyzer.analyze(model.colors, style: model.settings.style)
        VStack(alignment: .leading, spacing: 18) {
            details
            InspectorSection(title: "Analysis", systemImage: "chart.bar.xaxis") {
                AnalysisSummary(analysis: analysis, colors: model.colors)
            }
            InspectorSection(title: "Contrast Matrix", systemImage: "square.grid.3x3") {
                ScrollView(.horizontal, showsIndicators: false) {
                    ContrastMatrixView(colors: model.colors, threshold: .aaNormal, compact: true)
                }
                Text("Cell text is the row color on the column color. Badges use WCAG 2.2 AA (4.5:1).")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            InspectorSection(title: "Gradient", systemImage: "circle.bottomrighthalf.pattern.checkered") {
                GradientPreview(colors: model.colors, gamut: model.settings.gamut) { css in
                    Pasteboard.copy(css)
                    model.showToast("Copied CSS gradient")
                }
            }
            if let diagnostics = model.lastDiagnostics {
                InspectorSection(title: "Last Generation", systemImage: "sparkles") {
                    DiagnosticsView(diagnostics: diagnostics)
                }
            }
        }
    }

    private var details: some View {
        InspectorSection(title: "Palette", systemImage: "swatchpalette") {
            TextField("Name", text: Binding(get: { model.palette.name }, set: { model.renamePalette($0) }))
                .textFieldStyle(.roundedBorder)
                .font(.headline)
            TextField("Description", text: Binding(get: { model.palette.notes }, set: { value in
                model.perform("Edit Description", coalescingKey: "notes", animated: false) { $0.notes = value }
            }), axis: .vertical)
                .lineLimit(2...5)
                .textFieldStyle(.roundedBorder)
            TagEditor(tags: Binding(get: { model.palette.tags }, set: { value in
                model.perform("Edit Tags", animated: false) { $0.tags = value }
            }))
            HStack {
                Toggle(isOn: Binding(get: { model.palette.isFavorite }, set: { value in
                    model.perform(value ? "Favorite" : "Unfavorite", animated: false) { $0.isFavorite = value }
                })) {
                    Label("Favorite", systemImage: model.palette.isFavorite ? "star.fill" : "star")
                }
                .toggleStyle(.button)
                Spacer()
            }
            SuggestingField(title: "Project", value: Binding(get: { model.palette.project ?? "" }, set: { value in
                model.perform("Set Project", coalescingKey: "project", animated: false) { $0.project = value.isEmpty ? nil : value }
            }), suggestions: (try? services.library.allProjects()) ?? [])
            SuggestingField(title: "Collection", value: Binding(get: { model.palette.collection ?? "" }, set: { value in
                model.perform("Set Collection", coalescingKey: "collection", animated: false) { $0.collection = value.isEmpty ? nil : value }
            }), suggestions: (try? services.library.allCollections()) ?? [])
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 2) {
                GridRow {
                    Text("Created").foregroundStyle(.secondary)
                    Text(model.palette.createdAt, format: .dateTime.day().month().year().hour().minute())
                }
                GridRow {
                    Text("Updated").foregroundStyle(.secondary)
                    Text(model.palette.updatedAt, format: .dateTime.day().month().year().hour().minute())
                }
                GridRow {
                    Text("Source").foregroundStyle(.secondary)
                    Text(model.palette.source.summary).lineLimit(2)
                }
            }
            .font(.caption)
            Button {
                model.save(to: services.library)
            } label: {
                Label(model.linkedLibraryID == nil ? "Save to Library" : "Save Changes", systemImage: "square.and.arrow.down")
            }
            .disabled(model.linkedLibraryID != nil && !model.hasUnsavedChanges)
        }
    }
}

/// Comma/return separated tag entry with removable tokens.
struct TagEditor: View {
    @Binding var tags: [String]
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !tags.isEmpty {
                FlowLayout(spacing: 4) {
                    ForEach(tags, id: \.self) { tag in
                        HStack(spacing: 3) {
                            Text(tag).font(.caption)
                            Button {
                                tags.removeAll { $0 == tag }
                            } label: {
                                Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove tag \(tag)")
                        }
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Capsule().fill(.quaternary))
                    }
                }
            }
            TextField("Add tags (comma separated)", text: $draft)
                .textFieldStyle(.roundedBorder)
                .onSubmit(commit)
        }
    }

    private func commit() {
        let new = draft.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let merged = tags + new.filter { n in !tags.contains { $0.caseInsensitiveCompare(n) == .orderedSame } }
        if merged != tags { tags = merged }
        draft = ""
    }
}

/// Text field with a menu of existing values.
struct SuggestingField: View {
    let title: String
    @Binding var value: String
    let suggestions: [String]

    var body: some View {
        HStack(spacing: 4) {
            TextField(title, text: $value)
                .textFieldStyle(.roundedBorder)
            Menu {
                if suggestions.isEmpty { Text("No existing \(title.lowercased())s") }
                ForEach(suggestions, id: \.self) { s in Button(s) { value = s } }
                if !value.isEmpty {
                    Divider()
                    Button("Clear") { value = "" }
                }
            } label: {
                Image(systemName: "chevron.down")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Choose existing \(title.lowercased())")
        }
    }
}

/// Simple wrapping layout for tags and chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 300
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - Analysis

struct AnalysisSummary: View {
    let analysis: PaletteAnalysis
    let colors: [ColorValue]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(analysis.harmony.label).font(.headline)
                    Text(String(format: "Template fit %.0f%%", analysis.harmony.confidence * 100))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text(String(format: "%.0f", analysis.qualityScore * 100)).font(.title2.weight(.semibold)).monospacedDigit()
                    Text("Quality").font(.caption2).foregroundStyle(.secondary)
                }
                .help("Deterministic score from the same metrics the generator optimizes")
            }
            DistributionBars(title: "Lightness", values: analysis.lightness.values, colors: colors, maxValue: 1)
            DistributionBars(title: "Chroma", values: analysis.chroma.values, colors: colors, maxValue: max(0.2, analysis.chroma.maximum))
            HStack(spacing: 6) {
                Image(systemName: analysis.temperature.warmth >= 0 ? "sun.max" : "snowflake").accessibilityHidden(true)
                Text("\(analysis.temperature.label) · \(analysis.temperature.warm) warm · \(analysis.temperature.cool) cool · \(analysis.temperature.neutral) neutral")
            }
            .font(.caption)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(analysis.observations, id: \.self) { note in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("•").foregroundStyle(.secondary)
                        Text(note).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.caption)
                }
            }
        }
    }
}

struct DistributionBars: View {
    let title: String
    let values: [Double]
    let colors: [ColorValue]
    let maxValue: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(colors[safe: i]?.swiftUIColor ?? .gray)
                        .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(.separator.opacity(0.6), lineWidth: 0.5))
                        .frame(height: max(3, 36 * v / maxValue))
                }
            }
            .frame(height: 36, alignment: .bottom)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): " + values.map { String(format: "%.2f", $0) }.joined(separator: ", "))
    }
}

// MARK: - Contrast matrix

struct ContrastMatrixView: View {
    let colors: [ColorValue]
    var threshold: Contrast.Threshold = .aaNormal
    var compact = false
    var onSelectPair: ((Int, Int) -> Void)?

    var body: some View {
        let cell: CGFloat = compact ? max(12, min(40, 262 / CGFloat(max(1, colors.count + 1))))
                                    : max(46, min(72, 820 / CGFloat(colors.count + 1)))
        Grid(horizontalSpacing: 2, verticalSpacing: 2) {
            GridRow {
                Color.clear.frame(width: cell * 0.6, height: cell * 0.6)
                ForEach(Array(colors.enumerated()), id: \.offset) { _, c in
                    RoundedRectangle(cornerRadius: 3).fill(c.swiftUIColor).frame(width: cell, height: cell * 0.6)
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.separator.opacity(0.5), lineWidth: 0.5))
                }
            }
            ForEach(Array(colors.enumerated()), id: \.offset) { row, fg in
                GridRow {
                    RoundedRectangle(cornerRadius: 3).fill(fg.swiftUIColor).frame(width: cell * 0.6, height: cell)
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.separator.opacity(0.5), lineWidth: 0.5))
                    ForEach(Array(colors.enumerated()), id: \.offset) { column, bg in
                        matrixCell(fg: fg, bg: bg, row: row, column: column, size: cell)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func matrixCell(fg: ColorValue, bg: ColorValue, row: Int, column: Int, size: CGFloat) -> some View {
        let ratio = Contrast.ratio(fg, bg)
        let passes = ratio >= threshold.ratio
        Button {
            onSelectPair?(row, column)
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 3).fill(bg.swiftUIColor)
                if row != column && size >= 20 {
                    VStack(spacing: 0) {
                        Text(compact ? String(format: "%.1f", ratio) : String(format: "%.2f", ratio))
                            .font(.system(size: compact ? 9 : 13, weight: .bold, design: .rounded))
                            .foregroundStyle(fg.swiftUIColor)
                        if !compact {
                            Text(Contrast.Report(ratio: ratio).badge)
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(fg.swiftUIColor.opacity(0.85))
                        }
                    }
                }
            }
            .frame(width: size, height: size)
            .overlay(alignment: size >= 20 ? .topTrailing : .center) {
                if row != column {
                    Image(systemName: passes ? "checkmark" : "xmark")
                        .font(.system(size: compact ? 6 : 8, weight: .black))
                        .foregroundStyle(bg.foreground)
                        .padding(2)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.separator.opacity(0.5), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        // Diagonal cells stay full-strength swatches: disabling them would
        // dim the color itself.
        .allowsHitTesting(onSelectPair != nil && row != column)
        .help(row == column ? "Same color" : String(format: "%@ on %@: %.2f:1 — %@", fg.hex, bg.hex, ratio, Contrast.Report(ratio: ratio).badge))
        .accessibilityLabel(row == column ? "Same color" : String(format: "Color %d on color %d, %.2f to 1, %@", row + 1, column + 1, ratio, passes ? "passes" : "fails"))
    }
}

// MARK: - Gradient

struct GradientPreview: View {
    let colors: [ColorValue]
    let gamut: RGBSpace
    let copyCSS: (String) -> Void
    @State private var start = 0
    @State private var end = 1
    @State private var space: InterpolationSpace = .oklch
    @State private var hue: HueInterpolation = .shorter
    @State private var throughAll = false

    var body: some View {
        let a = colors[safe: start] ?? .black
        let b = colors[safe: end] ?? .white
        let path = throughAll ? colors : [a, b]
        let stops = GradientInterpolator.stops(through: path, count: 32, space: space, hue: hue, gamut: gamut)
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(LinearGradient(colors: stops.map(\.swiftUIColor), startPoint: .leading, endPoint: .trailing))
                .frame(height: 44)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
                .accessibilityLabel("Gradient preview")
            Toggle("Through all colors", isOn: $throughAll)
            if !throughAll {
                HStack {
                    endpointPicker("From", selection: $start)
                    endpointPicker("To", selection: $end)
                }
            }
            HStack {
                Picker("Space", selection: $space) {
                    ForEach(InterpolationSpace.allCases) { Text($0.displayName).tag($0) }
                }
                Picker("Hue", selection: $hue) {
                    ForEach(HueInterpolation.allCases) { Text($0.displayName).tag($0) }
                }
                .disabled(space != .oklch)
            }
            .controlSize(.small)
            Button("Copy CSS Gradient") {
                let stopsCSS = path.map(\.hex).joined(separator: ", ")
                let method = space == .oklch ? "in oklch \(hue.rawValue) hue" : "in oklab"
                copyCSS("linear-gradient(to right \(method), \(stopsCSS))")
            }
            .controlSize(.small)
        }
        .onAppear { end = max(0, colors.count - 1) }
    }

    private func endpointPicker(_ title: String, selection: Binding<Int>) -> some View {
        Picker(title, selection: selection) {
            ForEach(Array(colors.enumerated()), id: \.offset) { i, c in
                Text("\(i + 1) · \(c.hex)").tag(i)
            }
        }
        .controlSize(.small)
    }
}
