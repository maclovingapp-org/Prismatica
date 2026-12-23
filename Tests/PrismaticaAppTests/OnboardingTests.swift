import AppKit
import MaclovingOnboarding
import SwiftUI
import Testing
@testable import Prismatica

/// The onboarding pages, and an offscreen render of each one in light and dark for the owner's review.
/// Nothing is activated or shown on screen: windows sit far off screen and are drawn with `cacheDisplay`,
/// so glass capsules appear flat. Set PRISMATICA_ONBOARDING_DIR to keep the PNGs.
@MainActor
struct OnboardingTests {
    @Test func pagesFollowTheTemplateRules() {
        MaclovingOnboarding.previewAppName = "Prismatica"
        defer { MaclovingOnboarding.previewAppName = nil }
        let pages = PrismaticaOnboarding.pages()
        #expect((2...4).contains(pages.count))
        #expect(pages.first?.id == "welcome")
        #expect(pages.last?.id == "done")
        #expect(pages.allSatisfy { !$0.isRequired })
    }

    @Test func rendersEveryPageInLightAndDark() async throws {
        let app = NSApplication.shared
        let iconURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/AppIcon.icns")
        // The app's real, current icon file, as the bundle would supply it.
        app.applicationIconImage = try #require(NSImage(contentsOf: iconURL))
        MaclovingOnboarding.previewAppName = "Prismatica"
        defer { MaclovingOnboarding.previewAppName = nil }

        let pages = PrismaticaOnboarding.pages()
        let dir = ProcessInfo.processInfo.environment["PRISMATICA_ONBOARDING_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        if let dir { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }

        for (index, page) in pages.enumerated() {
            for (label, name) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let flow = OnboardingFlow(pages: pages, startAt: index)
                let window = NSWindow(contentRect: NSRect(x: -9000, y: -9000, width: 600, height: 500),
                                      styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .hidden
                window.isReleasedWhenClosed = false
                window.standardWindowButton(.miniaturizeButton)?.isHidden = true
                window.standardWindowButton(.zoomButton)?.isHidden = true
                window.appearance = NSAppearance(named: name)
                window.backgroundColor = name == .darkAqua ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1)
                window.contentView = NSHostingView(rootView: MaclovingOnboardingView(flow: flow)
                    .environment(\.controlActiveState, .key))
                try await Task.sleep(for: .milliseconds(1700))
                let frame = try #require(window.contentView?.superview)
                frame.layoutSubtreeIfNeeded()
                let rep = try #require(frame.bitmapImageRepForCachingDisplay(in: frame.bounds))
                frame.cacheDisplay(in: frame.bounds, to: rep)
                #expect(rep.pixelsWide > 0)
                if let dir {
                    let url = dir.appendingPathComponent(String(format: "%02d-%@-%@.png", index + 1, page.id, label))
                    try rep.representation(using: .png, properties: [:])?.write(to: url)
                }
                window.close()
            }
        }
    }
}
