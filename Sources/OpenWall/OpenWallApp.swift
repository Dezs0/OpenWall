import AppKit
import SwiftUI

@main
struct OpenWallApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var controller = WallpaperController.shared

    var body: some Scene {
        MenuBarExtra("OpenWall", systemImage: "play.rectangle.on.rectangle") {
            MenuView()
                .environmentObject(controller)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu bar only: no Dock icon, even when run with `swift run`.
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            let firstLaunch = !UserDefaults.standard.bool(forKey: "hasLaunched")
            WallpaperController.shared.start()
            if firstLaunch {
                MainWindowController.shared.show()
            }
        }
    }

    /// Opening the app again (Finder, Spotlight, Dock) brings up the main window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated {
            MainWindowController.shared.show()
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            WallpaperController.shared.stop()
        }
    }
}
