import SwiftUI
import ColorEngine
import PrismaticaCore

/// Precise color editing: native ColorPicker, perceptual OKLCH sliders and
/// numeric fields for every supported color space. Used by the swatch popover
/// and the inspector.
struct ColorEditor: View {
    let color: ColorValue
    var showsPicker = true
    let onChange: (ColorValue) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if showsPicker {
                HStack(spacing: 10) {
                    ColorPicker("System color picker", selection: Binding(
                        get: { color.swiftUIColor },
                        set: { if let value = ColorValue(swiftUIColor: $0) { onChange(value) } }
                    ), supportsOpacity: true)
                    .labelsHidden()
                    .help("Open the system color picker")
                    Text("System Picker").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    GamutBadge(color: color)
                }
            }
            OKLCHSliders(color: color, onChange: onChange)
            Divider()
            ColorFieldsGrid(color: color, onChange: onChange)
        }
    }
}

struct GamutBadge: View {
    let color: ColorValue

    var body: some View {
        let label: String
        let symbol: String
        switch color.containingGamut {
        case .sRGB: label = "sRGB"; symbol = "checkmark.circle"
        case .displayP3: label = "Display P3"; symbol = "sparkle"
        case nil: label = "Beyond P3"; symbol = "exclamationmark.triangle"
        }
        return Label(label, systemImage: symbol)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(.quaternary))
            .help(color.containingGamut == .sRGB ? "Representable in sRGB" : "Wide-gamut color; sRGB exports use a gamut-mapped value")
    }
}

/// OKLCH sliders: the perceptual way to nudge lightness, chroma and hue.
///
/// A gray has no meaningful hue, so the last hue the user chose is remembered
/// while chroma is zero; raising chroma again restores that hue instead of
/// jumping to 0° (red).
struct OKLCHSliders: View {
    let color: ColorValue
    let onChange: (ColorValue) -> Void
    @State private var rememberedHue: Double?

    var body: some View {
        let lch = color.oklch
        let hue = lch.isNearNeutral ? (rememberedHue ?? lch.h) : lch.h
        VStack(spacing: 6) {
            sliderRow("Lightness", value: lch.l, range: 0...1, display: String(format: "%.0f%%", lch.l * 100)) {
                onChange(color.withOKLCH(l: $0, h: hue))
            }
            sliderRow("Chroma", value: lch.c, range: 0...0.37, display: String(format: "%.3f", lch.c)) {
                onChange(color.withOKLCH(c: $0, h: hue))
            }
            sliderRow("Hue", value: hue, range: 0...360, display: String(format: "%.0f°", hue)) {
                rememberedHue = $0
                onChange(color.withOKLCH(h: $0))
            }
        }
        .onChange(of: color) { _, new in
            let c = new.oklch
            if !c.isNearNeutral { rememberedHue = c.h }
        }
    }

    private func sliderRow(_ title: String, value: Double, range: ClosedRange<Double>, display: String,
                           set: @escaping @MainActor (Double) -> Void) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.caption).foregroundStyle(.secondary).frame(width: 62, alignment: .leading)
            Slider(value: Binding(get: { value }, set: set), in: range) { Text(title) }
                .labelsHidden()
                .controlSize(.small)
            Text(display).font(.caption.monospacedDigit()).frame(width: 46, alignment: .trailing)
        }
    }
}

/// Numeric fields for HEX, RGB, HSL, HSB, OKLCH, OKLab and Display P3.
struct ColorFieldsGrid: View {
    let color: ColorValue
    let onChange: (ColorValue) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HexField(color: color, onChange: onChange)
            let rgb = color.srgbMappedRGB
            TripleField(label: "RGB", values: [rgb.r * 255, rgb.g * 255, rgb.b * 255], digits: 0, names: ["Red", "Green", "Blue"]) { v in
                onChange(ColorValue(rgb: RGB(r: v[0] / 255, g: v[1] / 255, b: v[2] / 255), space: .sRGB, alpha: color.alpha))
            }
            let hsl = color.hsl
            TripleField(label: "HSL", values: [hsl.h, hsl.s * 100, hsl.l * 100], digits: 0, names: ["Hue", "Saturation", "Lightness"]) { v in
                onChange(ColorValue(hsl: HSL(h: v[0], s: v[1] / 100, l: v[2] / 100), alpha: color.alpha))
            }
            let hsv = color.hsv
            TripleField(label: "HSB", values: [hsv.h, hsv.s * 100, hsv.v * 100], digits: 0, names: ["Hue", "Saturation", "Brightness"]) { v in
                onChange(ColorValue(hsv: HSV(h: v[0], s: v[1] / 100, v: v[2] / 100), alpha: color.alpha))
            }
            let lch = color.oklch
            TripleField(label: "OKLCH", values: [lch.l * 100, lch.c, lch.h], digits: 3, names: ["Lightness percent", "Chroma", "Hue"]) { v in
                onChange(ColorValue(oklch: OKLCH(l: ColorMath.clamp01(v[0] / 100), c: max(0, v[1]), h: v[2]), alpha: color.alpha,
                                    authoredSpace: color.authoredSpace))
            }
            let lab = color.lab
            TripleField(label: "OKLab", values: [lab.l * 100, lab.a, lab.b], digits: 3, names: ["Lightness percent", "a", "b"]) { v in
                onChange(ColorValue(lab: OKLab(l: ColorMath.clamp01(v[0] / 100), a: v[1], b: v[2]), alpha: color.alpha,
                                    authoredSpace: color.authoredSpace))
            }
            let p3 = color.displayP3MappedRGB
            TripleField(label: "P3", values: [p3.r, p3.g, p3.b], digits: 3, names: ["Red", "Green", "Blue"]) { v in
                onChange(ColorValue(rgb: RGB(r: ColorMath.clamp01(v[0]), g: ColorMath.clamp01(v[1]), b: ColorMath.clamp01(v[2])),
                                    space: .displayP3, alpha: color.alpha))
            }
            HStack(spacing: 8) {
                Text("Alpha").font(.caption).foregroundStyle(.secondary).frame(width: 46, alignment: .leading)
                Slider(value: Binding(get: { color.alpha }, set: { onChange(color.with(alpha: $0)) }), in: 0...1) { Text("Alpha") }
                    .labelsHidden()
                    .controlSize(.small)
                Text(String(format: "%.0f%%", color.alpha * 100)).font(.caption.monospacedDigit()).frame(width: 40, alignment: .trailing)
            }
        }
    }
}

private struct HexField: View {
    let color: ColorValue
    let onChange: (ColorValue) -> Void
    @State private var text = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text("HEX").font(.caption).foregroundStyle(.secondary).frame(width: 46, alignment: .leading)
                TextField("HEX or any CSS color", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .focused($focused)
                    .onSubmit(commit)
                    .accessibilityLabel("HEX value")
            }
            if let error {
                Text(error).font(.caption2).foregroundStyle(.red).padding(.leading, 54)
            }
        }
        .onAppear { text = color.hexWithAlpha }
        .onChange(of: color) { _, new in if !focused { text = new.hexWithAlpha; error = nil } }
        .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
    }

    private func commit() {
        do {
            let parsed = try ColorParser.parse(text)
            error = nil
            if parsed != color { onChange(parsed) }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Three numeric fields that commit together.
private struct TripleField: View {
    let label: String
    let values: [Double]
    let digits: Int
    let names: [String]
    let commit: ([Double]) -> Void
    @State private var local: [Double] = [0, 0, 0]

    var body: some View {
        HStack(spacing: 6) {
            Text(label).font(.caption).foregroundStyle(.secondary).frame(width: 46, alignment: .leading)
            ForEach(0..<3, id: \.self) { i in
                TextField(names[i], value: Binding(get: { local[i] }, set: { local[i] = $0; commit(local) }),
                          format: .number.precision(.fractionLength(0...digits)))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.callout, design: .monospaced))
                    .multilineTextAlignment(.trailing)
                    .accessibilityLabel("\(label) \(names[i])")
            }
        }
        .onAppear { local = values }
        .onChange(of: values) { _, new in local = new }
    }
}

/// Popover opened by double-click, Return, or the rail's edit button.
struct SwatchEditorPopover: View {
    @Bindable var model: WorkspaceModel
    let swatchID: UUID

    var body: some View {
        if let swatch = model.swatches.first(where: { $0.id == swatchID }) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(swatch.color.swiftUIColor)
                        .frame(width: 44, height: 44)
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
                    VStack(alignment: .leading, spacing: 2) {
                        TextField("Name", text: Binding(get: { swatch.customName ?? "" }, set: { model.rename(swatchID, to: $0) }),
                                  prompt: Text(swatch.displayName))
                            .textFieldStyle(.plain)
                            .accessibilityLabel("Color name")
                            .font(.headline)
                        Text(swatch.color.hex).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle(isOn: Binding(get: { swatch.isLocked }, set: { _ in model.toggleLock(swatchID) })) {
                        Image(systemName: swatch.isLocked ? "lock.fill" : "lock.open")
                    }
                    .toggleStyle(.button)
                    .help(swatch.isLocked ? "Unlock" : "Lock")
                    .accessibilityLabel(swatch.isLocked ? "Unlock color" : "Lock color")
                }
                ColorEditor(color: swatch.color) { model.setColor($0, for: swatchID) }
            }
            .padding(16)
            .frame(width: 340)
        }
    }
}
