import SwiftUI
import ColorEngine
import PrismaticaCore

struct GeneratorToolbar: ToolbarContent {
    @Bindable var model: WorkspaceModel
    let library: PaletteLibrary
    @State private var isAdjustPresented = false
    @State private var isDescribePresented = false

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                Picker("Harmony", selection: $model.settings.harmony) {
                    ForEach(HarmonyMethod.allCases) { method in
                        Label(method.displayName, systemImage: method.symbolName).tag(method)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label(model.settings.harmony.displayName, systemImage: model.settings.harmony.symbolName)
            }
            // Applied to the menu (not the label) so the toolbar shows the
            // current value as text next to the icon.
            .labelStyle(.titleAndIcon)
            .help("Harmony: \(model.settings.harmony.summary)")

            Menu {
                Picker("Style", selection: $model.settings.style) {
                    ForEach(StyleProfile.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Label(model.settings.style.displayName, systemImage: "paintpalette")
            }
            .labelStyle(.titleAndIcon)
            .help("Style profile: \(model.settings.style.summary)")
        }

        // Secondary tools collapse into the overflow menu first on narrow windows.
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                isAdjustPresented.toggle()
            } label: {
                Label("Adjust", systemImage: "slider.horizontal.3")
            }
            .help("Generator adjustments, palette size, semantic roles and seed")
            .popover(isPresented: $isAdjustPresented, arrowEdge: .bottom) {
                GeneratorSettingsPopover(model: model)
            }

            Button {
                isDescribePresented.toggle()
            } label: {
                Label("Describe", systemImage: "text.bubble")
            }
            .help("Describe a palette in words")
            .popover(isPresented: $isDescribePresented, arrowEdge: .bottom) {
                DescribePopover(model: model, isPresented: $isDescribePresented)
            }
        }
        .visibilityPriority(.low)

        ToolbarSpacer(.fixed)

        ToolbarItem(placement: .primaryAction) {
            Button {
                model.isHistoryPresented.toggle()
            } label: {
                Label("History", systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90")
            }
            .help("Palettes generated this session")
            .popover(isPresented: $model.isHistoryPresented, arrowEdge: .bottom) {
                HistoryPopover(model: model)
            }
        }
        .visibilityPriority(.low)

        ToolbarItem(placement: .primaryAction) {
            Button {
                model.generate()
            } label: {
                Label("Generate", systemImage: "sparkles")
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(.glassProminent)
            .help("Generate a new palette (Space or ⌘↩)")
        }
        .visibilityPriority(.high)

        ToolbarSpacer(.fixed)

        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                model.save(to: library)
            } label: {
                Label("Save", systemImage: model.linkedLibraryID == nil ? "square.and.arrow.down" : "checkmark.circle")
            }
            .help(model.linkedLibraryID == nil ? "Save to Library (⌘S)" : "Save changes to Library (⌘S)")

            Button {
                model.isExportPresented = true
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .help("Export or share (⌘E)")
        }
    }
}

// MARK: - Adjustments popover

struct GeneratorSettingsPopover: View {
    @Bindable var model: WorkspaceModel
    @State private var seedText = ""

    var body: some View {
        Form {
            Section {
                Stepper(value: Binding(get: { model.count }, set: { model.setPaletteSize($0) }),
                        in: GenerationRequest.minimumSize...GenerationRequest.maximumSize) {
                    LabeledContent("Colors", value: "\(model.count)")
                }
                if model.settings.harmony == .custom {
                    Stepper(value: $model.settings.customHarmony.anchorCount, in: 1...6) {
                        LabeledContent("Hue anchors", value: "\(model.settings.customHarmony.anchorCount)")
                    }
                    LabeledContent("Anchor step") {
                        Slider(value: $model.settings.customHarmony.step, in: 10...180, step: 1) {
                            Text("Anchor step")
                        }
                        .labelsHidden()
                        Text("\(Int(model.settings.customHarmony.step))°").monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
            }
            Section("Tendencies") {
                PreferenceSlider(title: "Temperature", value: $model.settings.preferences.temperature, range: -1...1,
                                 minLabel: "Cool", maxLabel: "Warm")
                PreferenceSlider(title: "Chroma", value: $model.settings.preferences.chroma, range: -1...1,
                                 minLabel: "Soft", maxLabel: "Intense")
                PreferenceSlider(title: "Contrast", value: $model.settings.preferences.contrast, range: 0...1,
                                 minLabel: "Gentle", maxLabel: "Dramatic")
                PreferenceSlider(title: "Diversity", value: $model.settings.preferences.diversity, range: 0...1,
                                 minLabel: "Tight", maxLabel: "Adventurous")
                LightnessRangeControl(range: $model.settings.preferences.lightnessRange)
            }
            Section("Roles & Gamut") {
                Toggle("Semantic roles", isOn: Binding(get: { model.settings.semanticMode }, set: { model.setSemanticMode($0) }))
                    .help("Generate background, text, primary, accent and status roles with contrast constraints")
                if model.settings.semanticMode {
                    Picker("Theme", selection: $model.settings.semanticTheme) {
                        ForEach(SemanticTheme.allCases) { Text($0.displayName).tag($0) }
                    }
                    Picker("Text contrast", selection: $model.settings.textContrast) {
                        Text("AA · 4.5:1").tag(Contrast.Threshold.aaNormal)
                        Text("AAA · 7:1").tag(Contrast.Threshold.aaa)
                        Text("AA Large · 3:1").tag(Contrast.Threshold.aaLarge)
                    }
                }
                Toggle("Allow Display P3 colors", isOn: $model.settings.wideGamut)
                    .help("Explore wide-gamut colors. Exports state whether values are sRGB or Display P3.")
            }
            Section("Seed") {
                if let seed = model.currentSeed {
                    LabeledContent("Current") {
                        Text(String(seed)).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        Button {
                            Pasteboard.copy(String(seed))
                            model.showToast("Copied seed")
                        } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.borderless)
                        .help("Copy seed")
                        .accessibilityLabel("Copy seed")
                    }
                }
                HStack {
                    TextField("Seed number or phrase", text: $seedText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { model.generate(fromSeedText: seedText) }
                    Button("Reproduce") { model.generate(fromSeedText: seedText) }
                        .disabled(seedText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Text("The same seed, settings and locks always produce the same palette.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let diagnostics = model.lastDiagnostics {
                Section("Why this palette") {
                    DiagnosticsView(diagnostics: diagnostics)
                }
            }
            Section {
                Button("Reset Adjustments") { model.resetGeneratorAdjustments() }
            }
        }
        .formStyle(.grouped)
        .frame(width: 360)
        .frame(maxHeight: 640)
    }
}

struct PreferenceSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let minLabel: String
    let maxLabel: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.callout)
            Slider(value: $value, in: range) {
                Text(title)
            } minimumValueLabel: {
                Text(minLabel).font(.caption2).foregroundStyle(.secondary)
            } maximumValueLabel: {
                Text(maxLabel).font(.caption2).foregroundStyle(.secondary)
            }
            .labelsHidden()
            .accessibilityValue(String(format: "%.2f", value))
        }
    }
}

struct LightnessRangeControl: View {
    @Binding var range: ClosedRange<Double>

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Lightness range").font(.callout)
                Spacer()
                Text(String(format: "%.0f–%.0f%%", range.lowerBound * 100, range.upperBound * 100))
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { range.lowerBound }, set: { range = min($0, range.upperBound - 0.05)...range.upperBound }), in: 0...0.95) {
                Text("Minimum lightness")
            }
            .labelsHidden()
            Slider(value: Binding(get: { range.upperBound }, set: { range = range.lowerBound...max($0, range.lowerBound + 0.05) }), in: 0.05...1) {
                Text("Maximum lightness")
            }
            .labelsHidden()
        }
    }
}

struct DiagnosticsView: View {
    let diagnostics: GenerationDiagnostics

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent("Template", value: diagnostics.templateName)
            LabeledContent("Score", value: String(format: "%.1f / 100", diagnostics.total * 100))
            LabeledContent("Work", value: String(format: "%d candidates · %.1f ms", diagnostics.candidatesEvaluated, diagnostics.durationMilliseconds))
            ForEach(ScoreTerm.allCases.filter { diagnostics.terms[$0] != nil }) { term in
                if let t = diagnostics.terms[term] {
                    HStack(spacing: 6) {
                        Text(term.displayName).font(.caption).frame(width: 118, alignment: .leading)
                        ProgressView(value: t.score).progressViewStyle(.linear)
                        Text(String(format: "%.0f", t.score * 100)).font(.caption2).monospacedDigit().frame(width: 26, alignment: .trailing)
                    }
                    .help(term.explanation)
                    .accessibilityElement(children: .combine)
                }
            }
            let unsatisfied = diagnostics.unsatisfiedConstraints
            if !unsatisfied.isEmpty {
                Divider()
                Label("\(unsatisfied.count) role constraint\(unsatisfied.count == 1 ? "" : "s") not met", systemImage: "exclamationmark.triangle")
                    .font(.caption.weight(.semibold))
                ForEach(unsatisfied) { c in
                    Text("• \(c.summary) — \(c.measured)").font(.caption2).foregroundStyle(.secondary)
                }
            } else if !diagnostics.constraints.isEmpty {
                Label("All \(diagnostics.constraints.count) role constraints met", systemImage: "checkmark.seal")
                    .font(.caption)
            }
        }
    }
}

// MARK: - Describe

struct DescribePopover: View {
    @Bindable var model: WorkspaceModel
    @Binding var isPresented: Bool
    @AppStorage(PreferenceKey.useOnDeviceModel) private var useOnDeviceModel = true
    @State private var text = ""
    @State private var isWorking = false
    @FocusState private var focused: Bool

    private let examples = ["calm healthcare dashboard", "autumn editorial", "cyberpunk neon night", "luxury finance, dark"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Describe a palette").font(.headline)
            TextField("e.g. playful ocean summer", text: $text, axis: .vertical)
                .lineLimit(1...3)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(run)
            HStack(spacing: 6) {
                ForEach(examples, id: \.self) { example in
                    Button(example) { text = example; run() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
            .lineLimit(1)
            if !model.intentSummary.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Understood").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(model.intentSummary.joined(separator: " · ")).font(.caption)
                }
            }
            HStack {
                Label(footnote, systemImage: DescribeService.isOnDeviceModelAvailable && useOnDeviceModel ? "cpu" : "text.magnifyingglass")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                if !model.intentSummary.isEmpty {
                    Button("Clear") { model.clearIntent() }
                }
                Button {
                    run()
                } label: {
                    if isWorking { ProgressView().controlSize(.small) } else { Text("Generate") }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || isWorking)
            }
        }
        .padding(16)
        .frame(width: 440)
        .onAppear { focused = true }
    }

    private var footnote: String {
        if DescribeService.isOnDeviceModelAvailable && useOnDeviceModel {
            "Interpreted on this Mac with Apple’s on-device model, plus keywords"
        } else {
            "Interpreted offline with Prismatica’s keyword map"
        }
    }

    private func run() {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return }
        isWorking = true
        Task {
            let interpretation = await DescribeService.interpret(query, allowModel: useOnDeviceModel)
            model.applyInterpretation(interpretation, text: query)
            isWorking = false
            if interpretation.intent.isEmpty {
                model.showToast("No known concepts — generated from the phrase as a seed")
            }
        }
    }
}

// MARK: - History

struct HistoryPopover: View {
    @Bindable var model: WorkspaceModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Session History").font(.headline)
                Spacer()
                Text("\(model.history.count)").font(.caption).foregroundStyle(.secondary)
                Button("Clear") { model.clearHistory() }
                    .disabled(model.history.count < 2)
            }
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(model.history.reversed()) { entry in
                        Button {
                            model.restoreHistory(entry)
                        } label: {
                            HStack(spacing: 10) {
                                SwatchStrip(colors: entry.swatches.map(\.color), cornerRadius: 4)
                                    .frame(height: 26)
                                VStack(alignment: .trailing, spacing: 0) {
                                    Text(entry.date, style: .time).font(.caption2).monospacedDigit()
                                    Text(entry.label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                }
                                .frame(width: 96, alignment: .trailing)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Restore this palette (undoable)")
                        .accessibilityLabel("Restore palette from \(entry.date.formatted(date: .omitted, time: .standard))")
                    }
                }
            }
            .frame(height: 360)
            Text("Restoring is undoable with ⌘Z.").font(.caption2).foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(width: 380)
    }
}
