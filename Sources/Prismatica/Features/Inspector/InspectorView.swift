import SwiftUI
import ColorEngine
import PrismaticaCore

/// Contextual inspector: swatch or palette details for the working palette,
/// library item details in the Library, extraction settings for Images.
struct InspectorView: View {
    @Bindable var model: WorkspaceModel

    var body: some View {
        content
            // Keep the inspector column's min/max size constant across sections;
            // switching between Form- and ScrollView-based content otherwise
            // changes it mid-layout and AppKit aborts the constraint pass.
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }

    @ViewBuilder
    private var content: some View {
        switch model.section {
        case .library:
            LibraryInspector(model: model)
        case .images:
            ImageInspector(model: model, images: model.images)
        default:
            VStack(spacing: 0) {
                Picker("Inspector", selection: $model.inspectorTab) {
                    ForEach(InspectorTab.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                ScrollView {
                    Group {
                        switch model.inspectorTab {
                        case .color:
                            if let swatch = model.selectedSwatch {
                                SwatchInspector(model: model, swatch: swatch)
                            } else {
                                ContentUnavailableView("No Color Selected", systemImage: "cursorarrow.click",
                                                       description: Text("Click a swatch to inspect it."))
                            }
                        case .palette:
                            PaletteInspector(model: model)
                        }
                    }
                    .padding(14)
                }
            }
        }
    }
}

// MARK: - Swatch

struct SwatchInspector: View {
    @Bindable var model: WorkspaceModel
    let swatch: Swatch
    @State private var variationKind: VariationKind = .shades

    private var gamut: RGBSpace { model.settings.gamut }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            InspectorSection(title: "Edit", systemImage: "slider.horizontal.3") {
                ColorEditor(color: swatch.color) { model.setColor($0, for: swatch.id) }
            }
            metrics
            InspectorSection(title: "Values", systemImage: "number") {
                ForEach(ColorFormat.allCases) { format in
                    CopyableValueRow(label: format.displayName, value: ColorFormatter.string(swatch.color, format: format)) {
                        model.copy(swatch.id, format: format)
                    }
                }
            }
            variations
            InspectorSection(title: "Harmony Suggestions", systemImage: "circle.hexagongrid") {
                ForEach(ColorVariations.harmonySuggestions(for: swatch.color, gamut: gamut), id: \.name) { suggestion in
                    HStack {
                        Text(suggestion.name).font(.caption).frame(width: 118, alignment: .leading)
                        ColorChipRow(colors: suggestion.colors, height: 20) { color in
                            model.setColor(color, for: swatch.id, actionName: "Apply Suggestion", coalesce: false)
                        } add: { color in
                            addColor(color)
                        }
                    }
                }
            }
            InspectorSection(title: "Similar Colors", systemImage: "circle.grid.cross") {
                ColorChipRow(colors: ColorVariations.similar(to: swatch.color, gamut: gamut), height: 24) { color in
                    model.setColor(color, for: swatch.id, actionName: "Apply Similar Color", coalesce: false)
                } add: { color in
                    addColor(color)
                }
                Text("Nearest names: " + ColorNaming.nearest(to: swatch.color, count: 3).map(\.name).joined(separator: ", "))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func addColor(_ color: ColorValue) {
        guard model.canAdd else { return }
        let new = Swatch(color: color)
        let at = (model.index(of: swatch.id) ?? model.count - 1) + 1
        model.perform("Add Color") { $0.swatches.insert(new, at: min(at, $0.swatches.count)) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(swatch.color.swiftUIColor)
                    .frame(height: 96)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
                Text(swatch.color.hex)
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .foregroundStyle(swatch.color.foreground)
                    .padding(12)
            }
            .accessibilityElement(children: .combine)
            TextField("Name", text: Binding(get: { swatch.customName ?? "" }, set: { model.rename(swatch.id, to: $0) }),
                      prompt: Text(swatch.displayName))
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Color name")
            HStack {
                Picker("Role", selection: Binding(get: { swatch.role }, set: { model.setRole($0, for: swatch.id) })) {
                    Text("No Role").tag(SemanticRole?.none)
                    Divider()
                    ForEach(SemanticRole.allCases) { Text($0.displayName).tag(Optional($0)) }
                }
                Toggle(isOn: Binding(get: { swatch.isLocked }, set: { _ in model.toggleLock(swatch.id) })) {
                    Label(swatch.isLocked ? "Locked" : "Lock", systemImage: swatch.isLocked ? "lock.fill" : "lock.open")
                }
                .toggleStyle(.button)
            }
        }
    }

    private var metrics: some View {
        let lch = swatch.color.oklch
        let luminance = Contrast.relativeLuminance(swatch.color)
        let text = Contrast.bestForeground(on: swatch.color)
        let ratio = Contrast.ratio(text, swatch.color)
        return InspectorSection(title: "Measurements", systemImage: "ruler") {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                GridRow { metricLabel("Lightness"); Text(String(format: "%.1f%%", lch.l * 100)) }
                GridRow { metricLabel("Chroma"); Text(String(format: "%.3f", lch.c)) }
                GridRow { metricLabel("Hue"); Text(lch.isNearNeutral ? String(format: "%.0f° (near-neutral)", lch.h) : String(format: "%.1f°", lch.h)) }
                GridRow { metricLabel("Rel. luminance"); Text(String(format: "%.4f", luminance)) }
                GridRow {
                    metricLabel("Best text")
                    HStack(spacing: 6) {
                        ColorDot(color: text, size: 12)
                        Text("\(text == .black || text == Contrast.nearBlack ? "Dark" : "Light") · \(String(format: "%.2f", ratio)):1")
                        ContrastBadge(ratio: ratio, compact: true)
                    }
                }
                GridRow { metricLabel("Gamut"); GamutBadge(color: swatch.color) }
            }
            .font(.callout.monospacedDigit())
            if !swatch.color.isInGamut(.sRGB) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 0) {
                        Rectangle().fill(swatch.color.swiftUIColor)
                        Rectangle().fill(swatch.color.mapped(to: .sRGB).swiftUIColor)
                    }
                    .frame(height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    Text("Left: original Display P3 · Right: sRGB-mapped export (\(swatch.color.mapped(to: .sRGB).hex), ΔEOK \(String(format: "%.3f", swatch.color.distance(to: swatch.color.mapped(to: .sRGB)))))")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .padding(.top, 4)
            }
        }
    }

    private func metricLabel(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).font(.caption)
    }

    private var variations: some View {
        InspectorSection(title: "Variations", systemImage: "square.stack.3d.down.right") {
            Picker("Variation", selection: $variationKind) {
                ForEach(VariationKind.allCases) { Text($0.displayName).tag($0) }
            }
            .labelsHidden()
            ColorChipRow(colors: ColorVariations.make(swatch.color, kind: variationKind, steps: 9, gamut: gamut), height: 30) { color in
                model.setColor(color, for: swatch.id, actionName: "Apply \(variationKind.displayName)", coalesce: false)
            } add: { color in
                addColor(color)
            }
            Text("\(variationKind.summary). Click to replace; ⌥-click to add.").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// A row of clickable color chips. Click replaces, ⌥-click (or context menu) adds.
struct ColorChipRow: View {
    let colors: [ColorValue]
    var height: CGFloat = 24
    let apply: (ColorValue) -> Void
    var add: ((ColorValue) -> Void)?

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(colors.enumerated()), id: \.offset) { _, color in
                Button {
                    if NSEvent.modifierFlags.contains(.option), let add { add(color) } else { apply(color) }
                } label: {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(color.swiftUIColor)
                        .frame(height: height)
                        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.separator.opacity(0.5), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .help("\(color.hex) — click to use, ⌥-click to add")
                .accessibilityLabel("Use \(ColorNaming.name(for: color)), \(color.hex)")
                .contextMenu {
                    Button("Use This Color") { apply(color) }
                    if let add { Button("Add to Palette") { add(color) } }
                    Button("Copy \(color.hex)") { Pasteboard.copy(color.hex) }
                }
            }
        }
    }
}
