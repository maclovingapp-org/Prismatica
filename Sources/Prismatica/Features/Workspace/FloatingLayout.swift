import SwiftUI
import AppKit

/// Layout metrics for the floating window design: a Liquid Glass window
/// backdrop with the content card and the inspector floating over it,
/// separated by a constant gap so no region ever touches another.
enum FloatingMetrics {
    static let gap: CGFloat = 10
    static let inspectorWidth: CGFloat = 316
    static let cardRadius: CGFloat = 18
    static let panelRadius: CGFloat = 22
    /// Below this window width the inspector floats over the content card
    /// instead of taking layout space.
    static let inspectorOverlayThreshold: CGFloat = 980
}

/// System Liquid Glass behind the whole window (AppKit's `NSGlassEffectView`).
/// It follows Reduce Transparency and Increase Contrast automatically.
struct WindowGlassBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.style = .regular
        view.cornerRadius = 0
        // A light, appearance-adaptive tint keeps the backdrop airy in light
        // mode and deep in dark mode whatever sits behind the window.
        view.tintColor = NSColor.windowBackgroundColor.withAlphaComponent(0.5)
        return view
    }

    func updateNSView(_ nsView: NSGlassEffectView, context: Context) {}
}

/// Workspace navigation as a floating bar in the toolbar. The toolbar gives
/// it system Liquid Glass; each item shows its name and shortcut as a
/// tooltip and keeps it as the VoiceOver label. The selection highlight is
/// one persistent shape that glides between items (it is a plain fill inside
/// the toolbar's glass, so `matchedGeometryEffect` is the right tool here);
/// under Reduce Motion it cross-fades in place instead.
struct SectionSwitcher: View {
    @Bindable var model: WorkspaceModel
    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SidebarSection.allCases) { section in
                SectionItem(section: section, isSelected: model.section == section,
                            highlightID: reduceMotion ? section.rawValue : "selection", namespace: selection) {
                    model.section = section
                }
            }
        }
        .padding(.horizontal, 2)
        // Scoped to the switcher: ⌘1…⌘5, menus and clicks all animate the
        // highlight the same way without animating the workspace swap.
        .animation(Motion.animation(.selection, reduceMotion: reduceMotion), value: model.section)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Workspaces")
    }
}

private struct SectionItem: View {
    let section: SidebarSection
    let isSelected: Bool
    let highlightID: String
    let namespace: Namespace.ID
    let action: () -> Void
    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Image(systemName: section.symbol)
                .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Color.accentColor : Color.primary.opacity(0.8))
                .frame(width: 36, height: 28)
                .background {
                    ZStack {
                        Capsule(style: .continuous)
                            .fill(Color.primary.opacity(isHovering && !isSelected ? 0.08 : 0))
                        if isSelected {
                            Capsule(style: .continuous)
                                .fill(Color.accentColor.opacity(0.18))
                                .matchedGeometryEffect(id: highlightID, in: namespace)
                        }
                    }
                }
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.pressFeedback)
        .onHover { isHovering = $0 }
        .animation(Motion.animation(.hover, reduceMotion: reduceMotion), value: isHovering)
        .help("\(section.title) (⌘\(String(section.shortcut.character)))")
        .accessibilityLabel(section.title)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

/// The main content region as an inset rounded card. Zen mode removes the
/// inset and rounding so the palette fills the window.
struct ContentCard<Content: View>: View {
    let isZen: Bool
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: isZen ? 0 : FloatingMetrics.cardRadius, style: .continuous)
        content
            .background(Color(nsColor: .windowBackgroundColor))
            .clipShape(shape)
            .overlay(shape.strokeBorder(.separator.opacity(isZen ? 0 : 0.7), lineWidth: 0.5))
            // The shadow is cast by a plain shape behind the card, not by the
            // card's content: a content shadow re-renders an offscreen pass of
            // every swatch on each frame of a palette or layout animation.
            .background {
                shape.fill(Color(nsColor: .windowBackgroundColor))
                    .shadow(color: .black.opacity(isZen ? 0 : 0.14), radius: 14, y: 5)
            }
    }
}

/// The inspector as a floating glass panel.
struct InspectorPanel: View {
    @Bindable var model: WorkspaceModel
    /// True when the panel floats over the content card (narrow windows).
    /// Glass over swatches would take on their colors, so the panel becomes
    /// solid there to keep fields legible and colors unambiguous.
    var isOverContent = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: FloatingMetrics.panelRadius, style: .continuous)
        let panel = InspectorView(model: model)
            .scrollContentBackground(.hidden)
            .clipShape(shape)
            .frame(width: FloatingMetrics.inspectorWidth)
            .frame(maxHeight: .infinity)
        Group {
            if isOverContent {
                // Shadow from the plain backing shape, not the panel's content
                // (cheap to composite while the panel slides).
                panel
                    .background(shape.fill(Color(nsColor: .windowBackgroundColor))
                        .shadow(color: .black.opacity(0.2), radius: 18, y: 6))
                    .overlay(shape.strokeBorder(.separator, lineWidth: 0.5))
            } else {
                panel.glassEffect(.regular, in: shape)
            }
        }
        .accessibilityElement(children: .contain)
            .accessibilityLabel("Inspector")
    }
}
