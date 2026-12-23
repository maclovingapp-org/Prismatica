import MaclovingOnboarding
import SwiftUI

/// Prismatica's first-run pages for the shared Macloving onboarding template.
/// The template draws the window, the app's real icon, the keyboard (Return
/// continues, Esc skips, ⌘[ goes back), VoiceOver and Help › Welcome to
/// Prismatica. These are only the pages: what the app does, how a palette is
/// made, and where to go next. Prismatica needs no permissions.
@MainActor
enum PrismaticaOnboarding {
    static func show() {
        MaclovingOnboarding.show(pages: pages) { _ in markShown() }
    }

    /// First launch only. People who saw the earlier welcome card in 1.0.0 don't see it again.
    static func showIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: PreferenceKey.didShowOnboarding) else { return }
        show()
    }

    private static func markShown() {
        UserDefaults.standard.set(true, forKey: PreferenceKey.didShowOnboarding)
    }

    @OnboardingBuilder
    static func pages() -> [OnboardingPage] {
        OnboardingPage.welcome(
            title: MaclovingOnboarding.welcomeTitle,
            message: "Make color palettes that hold together, check that they’re readable, and export them for your project. Everything stays on this Mac."
        ) {
            PaletteIllustration()
        }
        OnboardingPage.features(
            id: "how",
            title: "How a palette comes together",
            symbol: OnboardingSymbol("swatchpalette"),
            items: [
                OnboardingItem(symbol: "space", title: "Press Space for a new palette",
                               detail: "⌘↩ works too, even while a field has focus."),
                OnboardingItem(symbol: "lock.fill", title: "Lock the colors you like",
                               detail: "Press L or click the lock. Locked colors stay put on the next try."),
                OnboardingItem(symbol: "slider.horizontal.3", title: "Refine in the inspector",
                               detail: "Edit in OKLCH and see values and contrast. ⌃⌘I shows or hides it."),
                OnboardingItem(symbol: "square.and.arrow.up", title: "Export when it’s ready",
                               detail: "CSS, Tailwind, Swift, JSON tokens, Adobe ASE and more, with ⌘E.")
            ]
        )
        OnboardingPage.done(
            title: "You’re ready",
            message: "Press Space to make your first palette.",
            items: [
                OnboardingItem(symbol: "photo", title: "Start from a photo",
                               detail: "Drop an image on Images (⌘3) to pull its colors."),
                OnboardingItem(symbol: "circle.lefthalf.filled", title: "Check readability",
                               detail: "Contrast (⌘4) tests text pairs and color-blind views."),
                OnboardingItem(symbol: "keyboard", title: "Every shortcut",
                               detail: "Press ⌘/ for the full list.")
            ],
            finishTitle: "Start Making Palettes"
        )
    }
}

/// A small, static piece of the Generator: five columns of a real palette,
/// one of them locked, the way they look in the app.
private struct PaletteIllustration: View {
    private let swatches: [(hex: String, name: String, locked: Bool)] = [
        ("1F2A44", "Ink", false), ("3D6B8C", "Harbor", true), ("9DB8A0", "Sage", false),
        ("EDE6D6", "Linen", false), ("D9643A", "Ember", false)
    ]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(swatches, id: \.hex) { swatch in
                let color = Color(hex: swatch.hex)
                let ink: Color = swatch.hex == "EDE6D6" || swatch.hex == "9DB8A0" ? .black.opacity(0.8) : .white
                VStack(alignment: .leading, spacing: 2) {
                    if swatch.locked {
                        Image(systemName: "lock.fill").font(.caption)
                    }
                    Spacer(minLength: 0)
                    Text(swatch.hex).font(.system(.callout, design: .monospaced).weight(.semibold))
                    Text(swatch.name).font(.caption2).opacity(0.8)
                }
                .foregroundStyle(ink)
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(color)
            }
        }
        .frame(height: 112)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("A five-color palette in the Generator, with Harbor locked")
    }
}

private extension Color {
    init(hex: String) {
        let value = UInt32(hex, radix: 16) ?? 0
        self.init(.sRGB,
                  red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }
}
