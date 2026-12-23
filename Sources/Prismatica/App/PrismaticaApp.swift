import SwiftUI
import SwiftData
import AppKit
import PrismaticaCore
import MaclovingKit

@main
struct PrismaticaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var services = AppServices()
    @StateObject private var macloving = Macloving(appSlug: "prismatica")

    var body: some Scene {
        WindowGroup(AppIdentity.productName, id: "workspace") {
            MainWindowView()
                .environment(services)
                .frame(minWidth: 760, minHeight: 500)
        }
        .modelContainer(services.container)
        .defaultSize(width: 1320, height: 820)
        .windowToolbarStyle(.unified)
        .commands {
            AppCommands(services: services)
            MaclovingCommands(macloving: macloving)
        }

        Settings {
            SettingsView()
                .environment(services)
                .modelContainer(services.container)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSWindow.allowsAutomaticWindowTabbing = true
        Task { await GenerationService.warmUp() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

/// App-wide shared services: the SwiftData container and library façade.
@Observable
final class AppServices {
    let container: ModelContainer
    let library: PaletteLibrary
    /// Set when the on-disk store couldn't be opened and an in-memory store is in use.
    var storageWarning: String?

    init() {
        let container: ModelContainer
        var warning: String?
        do {
            container = try LibraryContainerFactory.makeContainer()
        } catch {
            appLog.error("Library store unavailable: \(error.localizedDescription, privacy: .public)")
            warning = "Your palette library couldn’t be opened (\(error.localizedDescription)). Changes this session won’t be saved to disk."
            do {
                container = try LibraryContainerFactory.makeContainer(inMemory: true)
            } catch {
                fatalError("SwiftData could not create even an in-memory store: \(error)")
            }
        }
        self.container = container
        library = PaletteLibrary(container: container)
        storageWarning = warning
        do {
            try library.seedSamplesIfNeeded()
        } catch {
            appLog.error("Couldn’t seed samples: \(error.localizedDescription, privacy: .public)")
        }
    }
}
