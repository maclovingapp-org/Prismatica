import SwiftUI
import ColorEngine
import PrismaticaCore

@Observable
final class ContrastLabState {
    var foreground: UUID?
    var background: UUID?
    var threshold: Contrast.Threshold = .aaNormal
    var severity: Double = 1
}

/// WCAG 2.2 contrast checking, nearest-fix suggestions and color-vision
/// simulation for the working palette. Results update live with every edit.
struct ContrastLabView: View {
    @Bindable var model: WorkspaceModel

    private var lab: ContrastLabState { model.contrastLab }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("Contrast ratios follow the WCAG 2.2 relative-luminance formula. Passing contrast is necessary but not sufficient for accessibility — size, weight, spacing, focus states and meaning conveyed without color all matter too.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let fg = swatch(lab.foreground, fallback: 0), let bg = swatch(lab.background, fallback: 1) {
                    PairPreview(model: model, foreground: fg, background: bg)
                    FixSuggestions(model: model, foreground: fg, background: bg)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("All Pairs").font(.title3.weight(.semibold))
                    Text("Row color as text on column color. Click a cell to preview that pair.")
                        .font(.caption).foregroundStyle(.secondary)
                    ScrollView(.horizontal) {
                        ContrastMatrixView(colors: model.colors, threshold: lab.threshold, compact: false) { row, column in
                            lab.foreground = model.swatches[row].id
                            lab.background = model.swatches[column].id
                        }
                        .padding(.bottom, 6)
                    }
                }
                ColorVisionSection(model: model)
            }
            .padding(24)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .onAppear(perform: ensurePair)
        .onChange(of: model.swatches.map(\.id)) { ensurePair() }
    }

    private func swatch(_ id: UUID?, fallback: Int) -> Swatch? {
        if let id, let s = model.swatches.first(where: { $0.id == id }) { return s }
        return model.swatches[safe: fallback]
    }

    /// Default to the most useful pair: best text candidate on the lightest/darkest color.
    private func ensurePair() {
        let ids = Set(model.swatches.map(\.id))
        if let f = lab.foreground, let b = lab.background, ids.contains(f), ids.contains(b) { return }
        let sorted = model.swatches.sorted { $0.color.oklch.l > $1.color.oklch.l }
        lab.background = sorted.first?.id
        lab.foreground = sorted.last?.id
    }
}

private struct PairPreview: View {
    @Bindable var model: WorkspaceModel
    let foreground: Swatch
    let background: Swatch

    var body: some View {
        let lab = model.contrastLab
        let ratio = Contrast.ratio(foreground.color, background.color)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                swatchPicker("Text", selection: Binding(get: { foreground.id }, set: { lab.foreground = $0 }))
                Button {
                    let f = lab.foreground
                    lab.foreground = lab.background
                    lab.background = f
                } label: {
                    Label("Swap", systemImage: "arrow.left.arrow.right")
                }
                .help("Swap text and background")
                swatchPicker("Background", selection: Binding(get: { background.id }, set: { lab.background = $0 }))
                Spacer()
            }
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("The quick brown fox jumps over the lazy dog.").font(.system(size: 14))
                    Text("Body 16 pt — Palettes are systems, not swatches.").font(.system(size: 16))
                    Text("Large 18.66 pt bold — Headlines").font(.system(size: 18.66, weight: .bold))
                    Text("Heading 24 pt").font(.system(size: 24, weight: .semibold))
                    Text("Display 34").font(.system(size: 34, weight: .bold, design: .rounded))
                    HStack(spacing: 10) {
                        Text("Button")
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .overlay(Capsule().strokeBorder(foreground.color.swiftUIColor, lineWidth: 1.5))
                        Image(systemName: "bell.badge.fill").font(.system(size: 20))
                        Image(systemName: "checkmark.circle").font(.system(size: 20))
                    }
                }
                .foregroundStyle(foreground.color.swiftUIColor)
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(background.color.swiftUIColor))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Preview of \(foreground.displayName) text on \(background.displayName)")

                VStack(alignment: .leading, spacing: 8) {
                    Text(String(format: "%.2f:1", ratio))
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .accessibilityLabel(String(format: "Contrast ratio %.2f to 1", ratio))
                    resultRow("Normal text AA", passes: ratio >= 4.5, need: "4.5:1")
                    resultRow("Large text AA", passes: ratio >= 3, need: "3:1")
                    resultRow("UI components & graphics", passes: ratio >= 3, need: "3:1")
                    resultRow("Normal text AAA", passes: ratio >= 7, need: "7:1")
                    resultRow("Large text AAA", passes: ratio >= 4.5, need: "4.5:1")
                    Text("Large text: ≥ 18 pt, or ≥ 14 pt bold.").font(.caption2).foregroundStyle(.secondary)
                }
                .frame(width: 250, alignment: .leading)
            }
        }
    }

    private func resultRow(_ title: String, passes: Bool, need: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: passes ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundStyle(passes ? .green : .secondary)
            Text(title)
            Spacer()
            Text(passes ? "Pass" : "Fail · \(need)").foregroundStyle(passes ? .primary : .secondary)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }

    private func swatchPicker(_ title: String, selection: Binding<UUID>) -> some View {
        Picker(title, selection: selection) {
            ForEach(Array(model.swatches.enumerated()), id: \.element.id) { i, s in
                Label {
                    Text("\(i + 1) · \(s.displayName) \(s.color.hex)")
                } icon: {
                    Image(nsImage: ColorSwatchIcon.image(for: s.color))
                }
                .tag(s.id)
            }
        }
        .fixedSize()
    }
}

/// Tiny NSImage swatches for menus (SwiftUI shapes don't render in menus).
enum ColorSwatchIcon {
    static func image(for color: ColorValue, size: CGFloat = 12) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
            color.nsColor.setFill()
            path.fill()
            NSColor.separatorColor.setStroke()
            path.lineWidth = 0.5
            path.stroke()
            return true
        }
        image.isTemplate = false
        return image
    }
}

private struct FixSuggestions: View {
    @Bindable var model: WorkspaceModel
    let foreground: Swatch
    let background: Swatch

    var body: some View {
        @Bindable var lab = model.contrastLab
        let target = lab.threshold.ratio
        let ratio = Contrast.ratio(foreground.color, background.color)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Nearest Fix").font(.title3.weight(.semibold))
                Spacer()
                Picker("Target", selection: $lab.threshold) {
                    ForEach(Contrast.Threshold.allCases) { Text("\($0.shortLabel) \(String(format: "%.1f", $0.ratio)):1").tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            if ratio >= target {
                Label("This pair already meets \(lab.threshold.shortLabel) (\(String(format: "%.2f", ratio)):1).", systemImage: "checkmark.seal")
                    .foregroundStyle(.secondary)
            } else {
                HStack(alignment: .top, spacing: 16) {
                    suggestion(title: "Adjust text", swatch: foreground, against: background, target: target)
                    suggestion(title: "Adjust background", swatch: background, against: foreground, target: target)
                }
                Text("Suggestions move OKLCH lightness only, keeping hue (and chroma where the gamut allows), and pick the smallest perceptual change (ΔEOK).")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func suggestion(title: String, swatch: Swatch, against other: Swatch, target: Double) -> some View {
        let fix = Contrast.nearestCompliant(adjusting: swatch.color, against: other.color, targetRatio: target + 0.005,
                                            space: model.settings.gamut)
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            if let fix {
                HStack(spacing: 10) {
                    ColorDot(color: swatch.color, size: 26)
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                    ColorDot(color: fix.color, size: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(fix.color.hex).font(.system(.callout, design: .monospaced))
                        Text(String(format: "%.2f:1 · ΔEOK %.3f", fix.ratio, fix.distance)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Button("Apply to \(swatch.displayName)") {
                    model.setColor(fix.color, for: swatch.id, actionName: "Fix Contrast", coalesce: false)
                }
                .disabled(swatch.isLocked)
                if swatch.isLocked {
                    Text("Unlock this color to apply.").font(.caption2).foregroundStyle(.secondary)
                }
            } else {
                Text("No lightness change of this color reaches the target against the other color.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.quaternary.opacity(0.5)))
    }
}

private struct ColorVisionSection: View {
    @Bindable var model: WorkspaceModel

    var body: some View {
        @Bindable var lab = model.contrastLab
        let result = ColorVisionRobustness.evaluate(model.colors)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Color-Vision Simulation").font(.title3.weight(.semibold))
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(String(format: "%.0f", result.score)).font(.title.weight(.bold)).monospacedDigit()
                    Text("Robustness / 100").font(.caption2).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            Text("Approximations using Machado et al. (2009) for dichromacy and luminance for achromatopsia. Real perception varies by person and display.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Text("Severity").font(.callout)
                Slider(value: $lab.severity, in: 0.2...1) { Text("Severity") }
                    .labelsHidden()
                    .frame(maxWidth: 240)
                Text(String(format: "%.0f%%", lab.severity * 100)).monospacedDigit().font(.callout)
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text("Typical vision").font(.callout).frame(width: 130, alignment: .leading)
                    SwatchStrip(colors: model.colors).frame(height: 34)
                }
                ForEach(ColorVisionDeficiency.allCases) { cvd in
                    GridRow {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(cvd.displayName).font(.callout)
                            Text(cvd.summary).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                        }
                        .frame(width: 130, alignment: .leading)
                        SwatchStrip(colors: model.colors.map { cvd.simulate($0, severity: lab.severity) }).frame(height: 34)
                    }
                }
            }
            if result.confusedPairs.isEmpty {
                Label("No pair collapses below ΔEOK \(String(format: "%.2f", ColorVisionRobustness.confusionThreshold)) under the simulations.", systemImage: "checkmark.seal")
                    .font(.callout)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Pairs that become hard to tell apart").font(.headline)
                    ForEach(Array(result.confusedPairs.prefix(8).enumerated()), id: \.offset) { _, pair in
                        HStack(spacing: 8) {
                            ColorDot(color: model.colors[pair.first], size: 14)
                            ColorDot(color: model.colors[pair.second], size: 14)
                            Text("\(pair.first + 1) & \(pair.second + 1) under \(pair.deficiency.displayName.lowercased())")
                            Text(String(format: "ΔEOK %.3f → %.3f", pair.normalDistance, pair.simulatedDistance))
                                .foregroundStyle(.secondary)
                        }
                        .font(.callout)
                    }
                    Text("Don’t rely on color alone for these pairs: add labels, patterns, icons or lightness differences.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct ContrastToolbar: ToolbarContent {
    @Bindable var model: WorkspaceModel

    // The WCAG target lives next to the fix suggestions it drives; the toolbar
    // keeps only the global Generate action.
    var body: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                model.generate()
            } label: {
                Label("Generate", systemImage: "sparkles")
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(.glassProminent)
            .help("Generate a new palette (⌘↩)")
        }
        .visibilityPriority(.high)
    }
}
