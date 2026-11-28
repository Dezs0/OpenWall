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
            WallpaperController.shared.start()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            WallpaperController.shared.stop()
        }
    }
}
