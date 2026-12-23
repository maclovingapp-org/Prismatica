import SwiftUI
import AppKit

/// Motion tokens. Every authored animation in the app goes through here so
/// timing stays consistent and Reduce Motion is handled in one place.
///
/// The values follow one rule: bounce is earned by momentum. Everything the
/// user clicks, hovers or toggles is critically damped (`.smooth`, no
/// overshoot); only motion that follows a drag (columns sliding aside while a
/// column is dragged) gets the small overshoot of `.snappy`.
///
/// Under Reduce Motion every token becomes a short ease-out with no travel or
/// overshoot (a cross-fade when paired with ``Motion/transition(_:reduceMotion:)``).
/// Motion is substituted, never removed, so state changes still read.
enum Motion {
    /// The named roles. Use these rather than writing an `Animation` inline.
    enum Token: CaseIterable {
        /// Hover highlights and the reveal of hover-only controls.
        case hover
        /// Release of a pressed control back to rest.
        case press
        /// A selection indicator moving between items.
        case selection
        /// Palette content changing: generate, undo, open, apply, resize reset.
        case content
        /// Panels and modes opened by a button or shortcut: inspector, Zen, overlays.
        case panel
        /// Columns sliding aside while a column is being dragged.
        case reorder
        /// Glass capsules (toast, status) materializing and dissolving.
        case glass

        /// Settling time of the full-motion spring, in seconds.
        var duration: Double {
            switch self {
            case .hover: 0.16
            case .press: 0.2
            case .selection: 0.3
            case .content: 0.32
            case .panel: 0.38
            case .reorder: 0.3
            case .glass: 0.3
            }
        }
    }

    /// Duration of the Reduce Motion substitute: short enough to feel
    /// immediate, long enough that a change is still noticed.
    static let reducedDuration: Double = 0.15

    /// Live system setting. Read at each mutation site, so it follows the
    /// switch in System Settings without a relaunch. Views prefer
    /// `@Environment(\.accessibilityReduceMotion)` and pass it explicitly.
    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// The animation for `token`, substituted under Reduce Motion.
    static func animation(_ token: Token, reduceMotion: Bool = Motion.reduceMotion) -> Animation {
        if reduceMotion { return .easeOut(duration: reducedDuration) }
        switch token {
        case .reorder:
            // Follows a drag, so a touch of overshoot is earned.
            return .snappy(duration: token.duration)
        default:
            return .smooth(duration: token.duration)
        }
    }

    static var hover: Animation { animation(.hover) }
    static var press: Animation { animation(.press) }
    static var selection: Animation { animation(.selection) }
    static var content: Animation { animation(.content) }
    static var panel: Animation { animation(.panel) }
    static var reorder: Animation { animation(.reorder) }
    static var glass: Animation { animation(.glass) }

    /// A slide from `edge` that becomes a plain cross-fade under Reduce
    /// Motion. For solid (non-glass) views only: glass never fades, it
    /// materializes (see `glassEffectTransition(.materialize)`).
    static func transition(_ edge: Edge, reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: edge).combined(with: .opacity)
    }

    /// Scale applied to a pressed control. A small nudge (well under 5%)
    /// that Reduce Motion drops entirely.
    static func pressedScale(reduceMotion: Bool) -> CGFloat { reduceMotion ? 1 : 0.94 }
}

/// Press feedback for plain icon buttons drawn over swatches and in custom
/// bars. Responds on pointer-down with no delay and springs back on release;
/// the pressed state dims too, so feedback survives Reduce Motion.
struct PressFeedbackButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? Motion.pressedScale(reduceMotion: reduceMotion) : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            // Down is immediate (the user is the animation); release springs.
            .animation(configuration.isPressed ? nil : Motion.animation(.press, reduceMotion: reduceMotion),
                       value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressFeedbackButtonStyle {
    static var pressFeedback: PressFeedbackButtonStyle { PressFeedbackButtonStyle() }
}
