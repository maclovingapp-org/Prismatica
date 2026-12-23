import SwiftUI
import ColorEngine
import PrismaticaCore

/// Real SwiftUI templates rendered with the palette mapped onto UI roles.
struct VisualizerView: View {
    @Bindable var model: WorkspaceModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let state = model.visualizer
        let theme = ThemeResolver.resolve(swatches: model.swatches, isDark: state.isDark, overrides: state.overrides)
        FittedTemplate {
            Group {
                switch state.template {
                case .dashboard: DashboardTemplate(theme: theme)
                case .marketing: MarketingTemplate(theme: theme)
                case .editorial: EditorialTemplate(theme: theme)
                case .chart: ChartTemplate(theme: theme)
                case .mobile: MobileTemplate(theme: theme)
                case .tokens: TokenSpecimenTemplate(theme: theme)
                }
            }
            .environment(\.colorScheme, state.isDark ? .dark : .light)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            // Shadow from a plain shape behind the template, not from the
            // template's content (an offscreen pass of the whole template on
            // every frame of a theme change or window resize).
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(theme[.background])
                    .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
            }
            // Light and dark ease between themes instead of cutting.
            .animation(Motion.animation(.content, reduceMotion: reduceMotion), value: state.isDark)
        }
        .background(Color(nsColor: .underPageBackgroundColor))
    }
}

/// Templates are designed at desktop sizes; this scales them down to fit the
/// available width (never up) so they are always seen whole.
private struct FittedTemplate<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var natural: CGSize = .zero
    private let margin: CGFloat = 32

    var body: some View {
        GeometryReader { proxy in
            let available = max(100, proxy.size.width - margin * 2)
            let scale = natural.width > 0 ? min(1, available / natural.width) : 1
            ScrollView(.vertical) {
                content
                    .fixedSize()
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { natural = $0 }
                    .scaleEffect(scale, anchor: .topLeading)
                    .frame(width: natural.width * scale, height: natural.height * scale, alignment: .topLeading)
                    .padding(margin)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

struct VisualizerToolbar: ToolbarContent {
    @Bindable var model: WorkspaceModel
    @State private var isRolesPresented = false

    var body: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Picker("Template", selection: Binding(get: { model.visualizer.template }, set: { model.visualizer.template = $0 })) {
                    ForEach(VisualizerTemplate.allCases) { t in
                        Label(t.title, systemImage: t.symbol).tag(t)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label(model.visualizer.template.title, systemImage: model.visualizer.template.symbol)
            }
            .labelStyle(.titleAndIcon)
            .help("Preview template")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Toggle(isOn: Binding(get: { model.visualizer.isDark }, set: { model.visualizer.isDark = $0 })) {
                Label("Dark Context", systemImage: model.visualizer.isDark ? "moon.fill" : "sun.max")
            }
            .help("Preview in a light or dark context")
            Button {
                isRolesPresented.toggle()
            } label: {
                Label("Roles", systemImage: "person.crop.rectangle.stack")
            }
            .help("Map palette colors to UI roles")
            .popover(isPresented: $isRolesPresented, arrowEdge: .bottom) {
                RoleMappingEditor(model: model)
            }
        }
        ToolbarSpacer(.fixed)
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

struct RoleMappingEditor: View {
    @Bindable var model: WorkspaceModel

    var body: some View {
        let state = model.visualizer
        let theme = ThemeResolver.resolve(swatches: model.swatches, isDark: state.isDark, overrides: state.overrides)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Role Mapping").font(.headline)
                Spacer()
                Button("Automatic") { state.overrides = [:] }
                    .disabled(state.overrides.isEmpty)
            }
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                ForEach(ThemeRole.allCases) { role in
                    GridRow {
                        ColorDot(color: theme.value(role), size: 16)
                        Text(role.title).frame(width: 90, alignment: .leading)
                        Picker(role.title, selection: Binding(
                            get: { state.overrides[role] },
                            set: { state.overrides[role] = $0 }
                        )) {
                            Text(sourceLabel(theme: theme, role: role)).tag(UUID?.none)
                            Divider()
                            ForEach(Array(model.swatches.enumerated()), id: \.element.id) { i, s in
                                Label {
                                    Text("\(i + 1) · \(s.displayName)")
                                } icon: {
                                    Image(nsImage: ColorSwatchIcon.image(for: s.color))
                                }
                                .tag(Optional(s.id))
                            }
                        }
                        .labelsHidden()
                        .frame(width: 200)
                    }
                }
            }
            Divider()
            HStack {
                Button("Swap Primary ↔ Accent") { state.swap(.primary, .accent, resolved: theme) }
                Button("Swap Background ↔ Text") { state.swap(.background, .text, resolved: theme) }
            }
            .controlSize(.small)
            Text("Automatic uses swatch roles when set, otherwise picks by lightness, chroma and contrast, and derives any missing role.")
                .font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(width: 380)
    }

    private func sourceLabel(theme: ResolvedTheme, role: ThemeRole) -> String {
        switch theme.sources[role] {
        case .some(.some(let id)):
            if let i = model.index(of: id) { return "Automatic (color \(i + 1))" }
            return "Automatic"
        default:
            return "Automatic (derived \(theme.value(role).hex))"
        }
    }
}
