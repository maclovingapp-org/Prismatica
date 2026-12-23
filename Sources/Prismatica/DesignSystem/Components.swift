import SwiftUI
import AppKit
import ColorEngine
import PrismaticaCore

/// A compact row of color bars used for thumbnails and history.
struct SwatchStrip: View {
    let colors: [ColorValue]
    var cornerRadius: CGFloat = 6

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(colors.enumerated()), id: \.offset) { _, color in
                Rectangle().fill(color.swiftUIColor)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(.separator.opacity(0.6), lineWidth: 0.5)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Palette: " + colors.map { ColorNaming.name(for: $0) }.joined(separator: ", "))
    }
}

/// WCAG pass/fail badge. Uses text and a symbol, never color alone.
struct ContrastBadge: View {
    let ratio: Double
    var threshold: Contrast.Threshold = .aaNormal
    var compact = false

    var passes: Bool { ratio >= threshold.ratio }

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: passes ? "checkmark.circle.fill" : "xmark.circle")
                .imageScale(.small)
            Text(compact ? threshold.shortLabel : "\(threshold.shortLabel) \(passes ? "Pass" : "Fail")")
        }
        .font(.caption2.weight(.semibold))
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .foregroundStyle(passes ? Color.primary : Color.secondary)
        .background(
            Capsule().fill(passes ? Color.green.opacity(0.18) : Color.secondary.opacity(0.12))
        )
        .overlay(Capsule().strokeBorder(passes ? Color.green.opacity(0.5) : Color.secondary.opacity(0.35), lineWidth: 0.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(threshold.shortLabel) \(passes ? "passes" : "fails") at \(String(format: "%.2f", ratio)) to 1")
    }
}

/// Titled group used across inspectors.
struct InspectorSection<Content: View>: View {
    let title: String
    var systemImage: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if let systemImage {
                    Label(title, systemImage: systemImage)
                } else {
                    Text(title)
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A label/value pair with a copy button.
struct CopyableValueRow: View {
    let label: String
    let value: String
    var onCopy: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 78, alignment: .leading)
            Text(value)
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            Button(action: onCopy) {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.borderless)
            .help("Copy \(label) value")
            .accessibilityLabel("Copy \(label) value")
        }
    }
}

/// Small colored dot with an outline so light colors stay visible.
struct ColorDot: View {
    let color: ColorValue
    var size: CGFloat = 14

    var body: some View {
        Circle()
            .fill(color.swiftUIColor)
            .frame(width: size, height: size)
            .overlay(Circle().strokeBorder(.separator, lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}

/// Transient confirmation ("Copied #1A2B3C") shown in a small glass capsule.
struct ToastView: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.callout.weight(.medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: .capsule)
            .accessibilityAddTraits(.updatesFrequently)
    }
}

extension View {
    /// Announces a message to VoiceOver.
    func announce(_ message: String?) -> some View {
        onChange(of: message) { _, new in
            guard let new else { return }
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                                 userInfo: [.announcement: new, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        }
    }
}
