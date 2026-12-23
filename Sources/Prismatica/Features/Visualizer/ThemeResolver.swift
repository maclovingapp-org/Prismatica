import SwiftUI
import ColorEngine
import PrismaticaCore

enum VisualizerTemplate: String, CaseIterable, Identifiable {
    case dashboard, marketing, editorial, chart, mobile, tokens

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: "Dashboard"
        case .marketing: "Marketing"
        case .editorial: "Editorial"
        case .chart: "Data Chart"
        case .mobile: "Mobile Card"
        case .tokens: "Tokens"
        }
    }

    var symbol: String {
        switch self {
        case .dashboard: "rectangle.split.3x1"
        case .marketing: "megaphone"
        case .editorial: "newspaper"
        case .chart: "chart.bar.xaxis"
        case .mobile: "iphone"
        case .tokens: "list.bullet.rectangle"
        }
    }
}

/// Roles the visualizer can map palette colors onto.
enum ThemeRole: String, CaseIterable, Identifiable {
    case background, surface, text, mutedText, border, primary, secondary, accent, success, warning, destructive, info

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mutedText: "Muted Text"
        default: rawValue.capitalized
        }
    }

    var semanticRole: SemanticRole {
        switch self {
        case .background: .background
        case .surface: .surface
        case .text: .text
        case .mutedText: .mutedText
        case .border: .border
        case .primary: .primary
        case .secondary: .secondary
        case .accent: .accent
        case .success: .success
        case .warning: .warning
        case .destructive: .destructive
        case .info: .info
        }
    }
}

@Observable
final class VisualizerState {
    var template: VisualizerTemplate = .dashboard
    var isDark = false
    /// Explicit role → swatch assignments; missing roles resolve automatically.
    var overrides: [ThemeRole: UUID] = [:]

    func swap(_ a: ThemeRole, _ b: ThemeRole, resolved: ResolvedTheme) {
        let ia = overrides[a] ?? resolved.sources[a] ?? nil
        let ib = overrides[b] ?? resolved.sources[b] ?? nil
        overrides[a] = ib
        overrides[b] = ia
    }
}

/// Concrete colors for every role plus where each came from.
struct ResolvedTheme {
    var colors: [ThemeRole: ColorValue]
    /// The swatch each role uses, or nil when derived.
    var sources: [ThemeRole: UUID?]
    var onPrimary: ColorValue
    var onAccent: ColorValue
    var palette: [ColorValue]

    subscript(_ role: ThemeRole) -> Color { (colors[role] ?? .black).swiftUIColor }
    func value(_ role: ThemeRole) -> ColorValue { colors[role] ?? .black }

    /// The role's color nudged in lightness (hue kept) until it reaches
    /// `ratio` against `surface` — for role colors drawn as text or icons.
    func readable(_ role: ThemeRole, on surface: ThemeRole, ratio: Double = 4.5) -> Color {
        let c = value(role)
        return (Contrast.nearestCompliant(adjusting: c, against: value(surface), targetRatio: ratio, space: .displayP3)?.color ?? c).swiftUIColor
    }
}

/// Maps a palette onto UI roles, honoring explicit semantic roles and user
/// overrides, and deriving missing roles so every template stays legible.
enum ThemeResolver {
    static func resolve(swatches: [Swatch], isDark: Bool, overrides: [ThemeRole: UUID]) -> ResolvedTheme {
        var colors: [ThemeRole: ColorValue] = [:]
        var sources: [ThemeRole: UUID?] = [:]
        let byID = Dictionary(uniqueKeysWithValues: swatches.map { ($0.id, $0) })
        var used = Set<UUID>()

        func assign(_ role: ThemeRole, _ swatch: Swatch) {
            colors[role] = swatch.color
            sources[role] = swatch.id
            used.insert(swatch.id)
        }
        func derive(_ role: ThemeRole, _ color: ColorValue) {
            colors[role] = GamutMapper.strictlyReduceChroma(color, to: .displayP3)
            sources[role] = .some(nil)
        }

        // 1. User overrides, then explicit semantic roles (only when they fit the context).
        for role in ThemeRole.allCases {
            if let id = overrides[role], let s = byID[id] { assign(role, s) }
        }
        for s in swatches {
            guard let semantic = s.role, let role = ThemeRole.allCases.first(where: { $0.semanticRole == semantic }),
                  colors[role] == nil else { continue }
            if role == .background && (s.color.oklch.l < 0.5) != isDark { continue }
            if role == .text && (s.color.oklch.l > 0.5) != isDark { continue }
            assign(role, s)
        }

        let chromatic = swatches.filter { !$0.color.oklch.isNearNeutral }.sorted { $0.color.oklch.c > $1.color.oklch.c }
        let hueHint = chromatic.first?.color.oklch.h ?? 250

        // 2. Background: the lightest (or darkest) swatch if it is extreme enough.
        if colors[.background] == nil {
            let candidate = isDark ? swatches.min { $0.color.oklch.l < $1.color.oklch.l }
                                   : swatches.max { $0.color.oklch.l < $1.color.oklch.l }
            if let c = candidate, isDark ? c.color.oklch.l < 0.3 : c.color.oklch.l > 0.9, c.color.oklch.c < 0.06 {
                assign(.background, c)
            } else {
                derive(.background, ColorValue(oklch: OKLCH(l: isDark ? 0.17 : 0.985, c: 0.008, h: hueHint)))
            }
        }
        let bg = colors[.background] ?? .white

        if colors[.surface] == nil {
            let bgL = bg.oklch
            if let near = swatches.first(where: { !used.contains($0.id) && abs($0.color.oklch.l - bgL.l) < 0.1 && abs($0.color.oklch.l - bgL.l) > 0.012 && $0.color.oklch.c < 0.05 }) {
                assign(.surface, near)
            } else {
                derive(.surface, ColorValue(oklch: OKLCH(l: bgL.l + (isDark ? 0.055 : -0.03), c: min(0.02, bgL.c + 0.004), h: bgL.isNearNeutral ? hueHint : bgL.h)))
            }
        }
        let surface = colors[.surface] ?? bg

        if colors[.text] == nil {
            let best = swatches.filter { !used.contains($0.id) }.max { Contrast.ratio($0.color, bg) < Contrast.ratio($1.color, bg) }
            if let best, Contrast.ratio(best.color, bg) >= 7, Contrast.ratio(best.color, surface) >= 4.5 {
                assign(.text, best)
            } else {
                derive(.text, ColorValue(oklch: OKLCH(l: isDark ? 0.95 : 0.2, c: 0.015, h: hueHint)))
            }
        }
        let text = colors[.text] ?? .black

        if colors[.mutedText] == nil {
            let mixed = GradientInterpolator.interpolate(text, bg, t: 0.38, space: .oklab, gamut: .displayP3)
            let fixed = Contrast.nearestCompliant(adjusting: mixed, against: bg, targetRatio: 4.6, space: .displayP3)?.color ?? mixed
            derive(.mutedText, fixed)
        }
        if colors[.border] == nil {
            derive(.border, GradientInterpolator.interpolate(bg, text, t: isDark ? 0.2 : 0.16, space: .oklab, gamut: .displayP3))
        }

        // 3. Brand roles: most chromatic remaining swatches, made usable on the background.
        let remaining = chromatic.filter { !used.contains($0.id) }
        var brandQueue = remaining
        for role in [ThemeRole.primary, .secondary, .accent] where colors[role] == nil {
            if let next = brandQueue.first(where: { cand in
                [ThemeRole.primary, .secondary, .accent].compactMap { colors[$0] }.allSatisfy { $0.distance(to: cand.color) > 0.08 }
            }) {
                brandQueue.removeAll { $0.id == next.id }
                assign(role, next)
            } else if let base = colors[.primary] {
                let offset: Double = role == .secondary ? 35 : 180
                derive(role, base.withOKLCH(h: base.oklch.h + offset))
            } else {
                derive(role, ColorValue(oklch: OKLCH(l: isDark ? 0.7 : 0.55, c: 0.16, h: hueHint)))
            }
        }

        // 4. Status roles keep conventional hues; reuse a palette color when one fits.
        let statusHues: [(ThemeRole, Double, Double)] = [(.success, 148, 30), (.warning, 72, 24), (.destructive, 27, 18), (.info, 245, 30)]
        for (role, hue, width) in statusHues where colors[role] == nil {
            if let match = swatches.first(where: {
                let l = $0.color.oklch
                return !l.isNearNeutral && l.c > 0.08 && ColorMath.hueDistance(l.h, hue) <= width
            }) {
                assign(role, match)
            } else {
                let l = isDark ? (role == .warning ? 0.82 : 0.72) : (role == .warning ? 0.68 : 0.55)
                derive(role, ColorValue(oklch: OKLCH(l: l, c: 0.16, h: hue)))
            }
        }

        let primary = colors[.primary] ?? .black
        let accent = colors[.accent] ?? primary
        return ResolvedTheme(colors: colors, sources: sources,
                             onPrimary: bestLabel(on: primary, candidates: [bg, text]),
                             onAccent: bestLabel(on: accent, candidates: [bg, text]),
                             palette: swatches.map(\.color))
    }

    private static func bestLabel(on surface: ColorValue, candidates: [ColorValue]) -> ColorValue {
        let best = candidates.max { Contrast.ratio($0, surface) < Contrast.ratio($1, surface) }
        if let best, Contrast.ratio(best, surface) >= 4.5 { return best }
        return Contrast.bestForeground(on: surface)
    }
}
