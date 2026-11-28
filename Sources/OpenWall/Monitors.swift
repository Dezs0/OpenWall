import AppKit
import CoreGraphics
import IOKit.ps

/// Tells whether the Mac is running on battery power, and calls back when that changes.
final class PowerMonitor {
    private var source: CFRunLoopSource?
    private let onChange: (Bool) -> Void
    private(set) var isOnBattery = PowerMonitor.readIsOnBattery()

    init(onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let src = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
            monitor.refresh()
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
            source = src
        }
    }

    deinit {
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
        }
    }

    private func refresh() {
        let value = PowerMonitor.readIsOnBattery()
        guard value != isOnBattery else { return }
        isOnBattery = value
        onChange(value)
    }

    static func readIsOnBattery() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
        else { return false }
        return (type as String) == kIOPSBatteryPowerValue
    }
}

/// Finds which displays are fully covered by another app's window
/// (a fullscreen app, or a maximised window), so playback there can pause.
enum CoverageDetector {
    static func coveredDisplays(among displays: [CGDirectDisplayID]) -> Set<CGDirectDisplayID> {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ignoredOwners: Set<String> = ["Window Server", "Dock", "Control Center", "SystemUIServer"]

        var covered = Set<CGDirectDisplayID>()
        for window in list {
            guard let layer = window[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = window[kCGWindowOwnerPID as String] as? Int32, pid != ownPID,
                  let boundsDict = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary)
            else { continue }
            if let owner = window[kCGWindowOwnerName as String] as? String, ignoredOwners.contains(owner) {
                continue
            }
            if let alpha = window[kCGWindowAlpha as String] as? Double, alpha < 0.99 {
                continue
            }
            for displayID in displays where !covered.contains(displayID) {
                let screenBounds = CGDisplayBounds(displayID)
                // A window covers the display when it spans the whole screen
                // (allowing for the menu bar strip at the top).
                let visible = bounds.intersection(screenBounds)
                if visible.width >= screenBounds.width - 1,
                   visible.height >= screenBounds.height - 40 {
                    covered.insert(displayID)
                }
            }
        }
        return covered
    }
}
