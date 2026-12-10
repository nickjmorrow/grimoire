import AppKit
import GrimoireUI
import SharedUI
import SwiftUI

/// Keeps the Dock icon on the current time of day (dawn, day, dusk or night) while the app runs, and sets the same
/// image as the bundle's custom icon so Finder, Spotlight and Launchpad follow it too. When the app is closed they keep
/// the last one set. The custom icon adds an Icon\r file to the bundle, so `codesign --verify` fails on the installed copy.
@MainActor final class DockIconUpdater: NSObject, NSApplicationDelegate {
    private var timer: Timer?

    func applicationDidFinishLaunching(_: Notification) {
        refresh()
        // the clock can jump (sleep, travel, manual change), so re-check on wake and on a system clock change as well as at each boundary
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    private func refresh() {
        let now = Date()
        if let image = NSImage(named: TimeOfDay.at(now).macImageName) {
            NSApp.applicationIconImage = image
            NSWorkspace.shared.setIcon(image, forFile: Bundle.main.bundlePath, options: [])
        }
        timer?.invalidate()
        let next = TimeOfDay.nextChange(after: now)
        timer = Timer.scheduledTimer(withTimeInterval: max(next.timeIntervalSince(now), 1) + 1, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }
}

@main
struct GrimoireMacApp: App {
    @NSApplicationDelegateAdaptor(DockIconUpdater.self) private var dockIcon

    private let graphFolder: URL = {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--graph"), i + 1 < args.count { return URL(fileURLWithPath: args[i + 1]) }
        if let env = ProcessInfo.processInfo.environment["GRIMOIRE_GRAPH"] { return URL(fileURLWithPath: env) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Grimoire")
    }()

    init() {
        AppSetup.configure()
        // Loads a build that scripts/build-mac.sh staged beside this one, once nothing is unsaved and he isn't using it.
        LiveReload.start()
    }

    var body: some Scene {
        WindowGroup { AppRoot(graphFolder: graphFolder) }
            .defaultSize(width: 1240, height: 820)
            .commands { GrimoireMenuCommands() }
    }
}
