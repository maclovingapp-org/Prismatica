import SwiftUI
import UniformTypeIdentifiers
import ColorEngine
import PrismaticaCore

/// The hero: an edge-to-edge row of flat color columns. Columns can be
/// resized by dragging the seams between them (double-click a seam to even
/// them out), reordered by dragging, and each exposes a compact action rail on
/// hover or focus. Every action is also in the context menu, the Palette menu
/// and the inspector, so hover is never the only path.
struct GeneratorCanvas: View {
    @Bindable var model: WorkspaceModel
    @AppStorage(PreferenceKey.secondaryLabel) private var secondaryLabel: SwatchLabel = .name
    @State private var settingsDebounce: Task<Void, Never>?

    private let minimumColumnWidth: CGFloat = 34

    var body: some View {
        GeometryReader { proxy in
            let widths = columnWidths(total: proxy.size.width)
            HStack(spacing: 0) {
                ForEach(Array(model.swatches.enumerated()), id: \.element.id) { index, swatch in
                    SwatchColumn(model: model, swatch: swatch, index: index, width: widths[safe: index] ?? 80,
                                 secondaryLabel: secondaryLabel)
                        .frame(width: widths[safe: index] ?? 80)
                        .overlay(alignment: .trailing) {
                            if index < model.swatches.count - 1 {
                                ColumnSeam(onDrag: { delta in resize(index: index, delta: delta, total: proxy.size.width) },
                                           onReset: { withAnimation(Motion.content) { model.columnWeights = [:] } })
                                    .offset(x: 5)
                            }
                        }
                        .zIndex(model.selectedSwatchID == swatch.id ? 1 : 0)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        // The window layout floats this canvas as an inset rounded card below
        // the toolbar, so the title and controls never sit on a swatch.
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Palette canvas, \(model.count) colors")
        .onChange(of: model.settings) { old, new in
            // Re-run the current seed so an adjustment shows its own effect
            // rather than a whole new random palette.
            guard old.semanticMode == new.semanticMode || new.semanticMode else { return }
            settingsDebounce?.cancel()
            settingsDebounce = Task {
                try? await Task.sleep(for: .milliseconds(180))
                guard !Task.isCancelled else { return }
                model.generate(seed: model.currentSeed)
            }
        }
        .onChange(of: model.editingSwatchID) { _, id in
            if let id { model.selectedSwatchID = id }
        }
    }

    /// Widths always sum to `total`. Custom weights are honored while every
    /// column keeps a minimum width; when even equal columns can't reach that
    /// minimum (narrow window, 12 colors) they simply share the space.
    private func columnWidths(total: CGFloat) -> [CGFloat] {
        let n = CGFloat(model.swatches.count)
        guard n > 0, total > 0 else { return [] }
        if total / n <= minimumColumnWidth { return Array(repeating: total / n, count: model.swatches.count) }
        let weights = model.swatches.map { CGFloat(model.columnWeights[$0.id] ?? 1) }
        let sum = weights.reduce(0, +)
        var widths = weights.map { total * $0 / sum }
        // Raise narrow columns to the minimum and take the difference
        // proportionally from the wider ones.
        let deficit = widths.filter { $0 < minimumColumnWidth }.reduce(0) { $0 + minimumColumnWidth - $1 }
        if deficit > 0 {
            let spare = widths.filter { $0 > minimumColumnWidth }.reduce(0) { $0 + $1 - minimumColumnWidth }
            widths = widths.map { w in
                w < minimumColumnWidth ? minimumColumnWidth : w - (w - minimumColumnWidth) / max(spare, 1) * deficit
            }
        }
        return widths
    }

    private func resize(index: Int, delta: CGFloat, total: CGFloat) {
        guard index + 1 < model.swatches.count, total > 0 else { return }
        let a = model.swatches[index].id, b = model.swatches[index + 1].id
        let weights = model.swatches.map { model.columnWeights[$0.id] ?? 1 }
        let sum = weights.reduce(0, +)
        let unit = sum / total
        let minWeight = minimumColumnWidth * unit
        var wa = (model.columnWeights[a] ?? 1) + delta * unit
        var wb = (model.columnWeights[b] ?? 1) - delta * unit
        if wa < minWeight { wb -= minWeight - wa; wa = minWeight }
        if wb < minWeight { wa -= minWeight - wb; wb = minWeight }
        model.columnWeights[a] = wa
        model.columnWeights[b] = wb
    }
}

/// Invisible, generous hit area between columns for resizing. The drag
/// tracks the pointer 1:1 with no animation; only the grip indicator eases.
private struct ColumnSeam: View {
    let onDrag: (CGFloat) -> Void
    let onReset: () -> Void
    @State private var last: CGFloat = 0
    @State private var isHovering = false
    @State private var isDragging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Rectangle()
            .fill(Color.clear)
            .frame(width: 10)
            .contentShape(Rectangle())
            .overlay {
                // Always in the tree and faded, so it can ease in and out and
                // stays visible for the whole drag even when the pointer
                // outruns the 10 pt seam.
                Capsule().fill(.white.opacity(0.55)).frame(width: 3, height: 44)
                    .shadow(color: .black.opacity(0.25), radius: 2)
                    .opacity(isHovering || isDragging ? 1 : 0)
                    .animation(Motion.animation(.hover, reduceMotion: reduceMotion), value: isHovering || isDragging)
            }
            .onHover { isHovering = $0 }
            // System resize cursor, owned by the view: no NSCursor push/pop
            // pairs to unbalance when a drag ends outside the seam.
            .pointerStyle(.columnResize)
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        isDragging = true
                        onDrag(value.translation.width - last)
                        last = value.translation.width
                    }
                    .onEnded { _ in
                        last = 0
                        isDragging = false
                    }
            )
            .onTapGesture(count: 2, perform: onReset)
            .help("Drag to resize columns · double-click to even them out")
            .accessibilityHidden(true)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

// MARK: - Column

struct SwatchColumn: View {
    @Bindable var model: WorkspaceModel
    let swatch: Swatch
    let index: Int
    let width: CGFloat
    let secondaryLabel: SwatchLabel
    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isSelected: Bool { model.selectedSwatchID == swatch.id }
    private var foreground: Color { swatch.color.foreground }
    private var isNarrow: Bool { width < 76 }
    private var isRailVisible: Bool { isHovering || isSelected }
    private var isEditing: Binding<Bool> {
        Binding(get: { model.editingSwatchID == swatch.id }, set: { model.editingSwatchID = $0 ? swatch.id : nil })
    }

    var body: some View {
        ZStack {
            Rectangle()
                .fill(swatch.color.swiftUIColor)
            VStack(spacing: 0) {
                Spacer(minLength: 60)
                if width >= 30 {
                    ActionRail(model: model, swatch: swatch, foreground: foreground, compact: isNarrow)
                        .opacity(isRailVisible ? 1 : 0)
                        .scaleEffect(isRailVisible || reduceMotion ? 1 : 0.96)
                        .allowsHitTesting(isRailVisible)
                        // One source for hover and selection alike (keyboard
                        // selection used to pop the rail in unanimated).
                        .animation(Motion.animation(.hover, reduceMotion: reduceMotion), value: isRailVisible)
                }
                Spacer(minLength: 16)
                labels
                    .padding(.bottom, 26)
            }
            .padding(.horizontal, 4)
        }
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        // Selection responds immediately; the double click (edit) is
        // recognized alongside it instead of delaying every single click.
        .simultaneousGesture(TapGesture(count: 2).onEnded { model.editingSwatchID = swatch.id })
        .onTapGesture {
            model.select(swatch.id)
            // Clicking the canvas ends text editing so Space generates again.
            if let window = NSApp.keyWindow, KeyMonitorView.isTextInput(window.firstResponder) {
                window.makeFirstResponder(nil)
            }
        }
        .popover(isPresented: isEditing, arrowEdge: .leading) {
            SwatchEditorPopover(model: model, swatchID: swatch.id)
        }
        .contextMenu { SwatchContextMenu(model: model, swatch: swatch) }
        .onDrag {
            model.draggingSwatchID = swatch.id
            let provider = NSItemProvider(object: swatch.color.hex as NSString)
            return provider
        } preview: {
            RoundedRectangle(cornerRadius: 10).fill(swatch.color.swiftUIColor).frame(width: 64, height: 64)
        }
        .onDrop(of: [UTType.plainText], delegate: SwatchDropDelegate(model: model, target: swatch))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityAction(named: swatch.isLocked ? "Unlock" : "Lock") { model.toggleLock(swatch.id) }
        .accessibilityAction(named: "Edit") { model.editingSwatchID = swatch.id }
        .accessibilityAction(named: "Copy HEX") { model.copy(swatch.id) }
        .accessibilityAction(named: "Move Left") { model.moveSwatch(swatch.id, to: index - 1) }
        .accessibilityAction(named: "Move Right") { model.moveSwatch(swatch.id, to: index + 1) }
        .accessibilityAction(named: "Duplicate") { model.duplicateSwatch(swatch.id) }
        .accessibilityAction(named: "Remove") { model.removeSwatch(swatch.id) }
        .accessibilityAction(named: "Add Color After") { model.addSwatch(after: swatch.id) }
    }

    private var accessibilityLabel: String {
        var parts = ["Color \(index + 1) of \(model.count)", swatch.displayName, swatch.color.hex]
        if let role = swatch.role { parts.append(role.displayName) }
        if swatch.isLocked { parts.append("locked") }
        return parts.joined(separator: ", ")
    }

    @ViewBuilder
    private var labels: some View {
        VStack(spacing: 6) {
            if swatch.isLocked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(foreground.opacity(0.9))
                    .accessibilityHidden(true)
            }
            Button {
                model.copy(swatch.id)
            } label: {
                let code = swatch.color.hex.replacingOccurrences(of: "#", with: "")
                if width < 52 {
                    // Rotated, with a layout frame matching its rotated bounds
                    // so the selection bar below never overlaps it.
                    Text(code)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .fixedSize()
                        .rotationEffect(.degrees(-90))
                        .frame(width: 18, height: 62)
                        .foregroundStyle(foreground)
                } else {
                    Text(code)
                        .font(.system(size: isNarrow ? 12 : min(26, max(15, width / 7.5)), weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .kerning(isNarrow ? 0 : 0.6)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .foregroundStyle(foreground)
                }
            }
            .buttonStyle(.plain)
            .help("Copy \(swatch.color.hex)")
            .accessibilityLabel("Copy \(swatch.color.hex)")
            if !isNarrow, let secondary = secondaryLabel.text(for: swatch) {
                Text(secondary)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(foreground.opacity(0.78))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            if !isNarrow, secondaryLabel != .role, let role = swatch.role {
                Text(role.displayName.uppercased())
                    .font(.system(size: 9.5, weight: .bold))
                    .kerning(0.8)
                    .foregroundStyle(foreground.opacity(0.7))
            }
            Capsule()
                .fill(foreground.opacity(isSelected ? 0.85 : 0))
                .frame(width: 22, height: 3)
                .animation(Motion.animation(.selection, reduceMotion: reduceMotion), value: isSelected)
                .accessibilityHidden(true)
        }
    }
}

/// Lock · edit · copy · move · duplicate · remove · add after.
private struct ActionRail: View {
    @Bindable var model: WorkspaceModel
    let swatch: Swatch
    let foreground: Color
    let compact: Bool

    var body: some View {
        VStack(spacing: compact ? 1 : 2) {
            RailButton(symbol: swatch.isLocked ? "lock.fill" : "lock.open", label: swatch.isLocked ? "Unlock (L)" : "Lock (L)",
                       foreground: foreground, compact: compact) { model.toggleLock(swatch.id) }
            RailButton(symbol: "slider.horizontal.3", label: "Edit color (Return)", foreground: foreground, compact: compact) {
                model.editingSwatchID = swatch.id
            }
            RailButton(symbol: "doc.on.doc", label: "Copy HEX (⌘C)", foreground: foreground, compact: compact) { model.copy(swatch.id) }
            Menu {
                Button("Move Left") { model.moveSwatch(swatch.id, to: (model.index(of: swatch.id) ?? 0) - 1) }
                Button("Move Right") { model.moveSwatch(swatch.id, to: (model.index(of: swatch.id) ?? 0) + 1) }
                Button("Move to Start") { model.moveSwatch(swatch.id, to: 0) }
                Button("Move to End") { model.moveSwatch(swatch.id, to: model.count - 1) }
            } label: {
                Image(systemName: "arrow.left.and.right")
                    .font(.system(size: compact ? 12 : 14, weight: .semibold))
                    .foregroundStyle(foreground)
                    .frame(width: compact ? 26 : 32, height: compact ? 26 : 32)
                    .contentShape(Circle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Move (drag the column, or ⌥⌘← / ⌥⌘→)")
            .accessibilityLabel("Move color")
            RailButton(symbol: "plus.square.on.square", label: "Duplicate (⌘D)", foreground: foreground, compact: compact) {
                model.duplicateSwatch(swatch.id)
            }
            .disabled(!model.canAdd)
            RailButton(symbol: "xmark", label: "Remove (Delete)", foreground: foreground, compact: compact) {
                model.removeSwatch(swatch.id)
            }
            .disabled(!model.canRemove)
            Capsule()
                .fill(foreground.opacity(0.22))
                .frame(width: compact ? 12 : 16, height: 1)
                .padding(.vertical, compact ? 2 : 4)
                .accessibilityHidden(true)
            // Inserts an interpolated color between this swatch and the next.
            RailButton(symbol: "plus", label: "Add color after (⌘=)", foreground: foreground, compact: compact) {
                model.addSwatch(after: swatch.id)
            }
            .disabled(!model.canAdd)
        }
        .padding(.vertical, compact ? 4 : 6)
        .padding(.horizontal, compact ? 1 : 3)
        // A faint tint of the swatch's own foreground groups the controls
        // without introducing a new color or glass over the content.
        .background(Capsule(style: .continuous).fill(foreground.opacity(0.08)))
        .overlay(Capsule(style: .continuous).strokeBorder(foreground.opacity(0.14), lineWidth: 0.5))
    }
}

private struct RailButton: View {
    let symbol: String
    let label: String
    let foreground: Color
    let compact: Bool
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: compact ? 12 : 14, weight: .semibold))
                // Lock ⇄ unlock swaps with the system symbol transition,
                // which adapts to Reduce Motion itself.
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(foreground.opacity(isEnabled ? 1 : 0.35))
                .frame(width: compact ? 26 : 32, height: compact ? 26 : 32)
                .background(Circle().fill(foreground.opacity(hovering && isEnabled ? 0.14 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.pressFeedback)
        .onHover { hovering = $0 }
        .animation(Motion.animation(.hover, reduceMotion: reduceMotion), value: hovering)
        .help(label)
        .accessibilityLabel(label)
    }
}

struct SwatchContextMenu: View {
    @Bindable var model: WorkspaceModel
    let swatch: Swatch

    var body: some View {
        Button(swatch.isLocked ? "Unlock" : "Lock") { model.toggleLock(swatch.id) }
        Button("Edit Color…") { model.editingSwatchID = swatch.id }
        Menu("Copy As") {
            ForEach(ColorFormat.allCases) { format in
                Button("\(format.displayName)  \(ColorFormatter.string(swatch.color, format: format))") {
                    model.copy(swatch.id, format: format)
                }
            }
        }
        Divider()
        Button("Add Color After") { model.addSwatch(after: swatch.id) }.disabled(!model.canAdd)
        Button("Duplicate") { model.duplicateSwatch(swatch.id) }.disabled(!model.canAdd)
        Button("Move Left") { model.moveSwatch(swatch.id, to: (model.index(of: swatch.id) ?? 0) - 1) }
        Button("Move Right") { model.moveSwatch(swatch.id, to: (model.index(of: swatch.id) ?? 0) + 1) }
        Menu("Role") {
            Button("None") { model.setRole(nil, for: swatch.id) }
            Divider()
            ForEach(SemanticRole.allCases) { role in
                Button(role.displayName) { model.setRole(role, for: swatch.id) }
            }
        }
        Divider()
        Button("Remove", role: .destructive) { model.removeSwatch(swatch.id) }.disabled(!model.canRemove)
    }
}

/// Live reordering while dragging a column; drops of plain-text colors from
/// other apps replace the target (if unlocked).
struct SwatchDropDelegate: DropDelegate {
    let model: WorkspaceModel
    let target: Swatch

    func dropEntered(info: DropInfo) {
        guard let dragging = model.draggingSwatchID, dragging != target.id,
              let to = model.index(of: target.id) else { return }
        // The drag owns this motion: neighbors slide aside on the reorder
        // spring (the model's default content animation would override an
        // outer withAnimation here).
        model.moveSwatch(dragging, to: to, animation: Motion.reorder)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: model.draggingSwatchID != nil ? .move : .copy)
    }

    func performDrop(info: DropInfo) -> Bool {
        if model.draggingSwatchID != nil {
            model.draggingSwatchID = nil
            return true
        }
        guard !target.isLocked, let provider = info.itemProviders(for: [UTType.plainText]).first else { return false }
        let targetID = target.id
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let text = object as? String, let color = try? ColorParser.parse(text) else { return }
            Task { @MainActor in model.setColor(color, for: targetID, actionName: "Drop Color", coalesce: false) }
        }
        return true
    }
}
