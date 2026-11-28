import AppKit
import CoreGraphics

/// A connected screen with a stable identifier that survives reboots and reconnects.
struct Display: Identifiable, Hashable {
    let id: String          // display UUID string
    let displayID: CGDirectDisplayID
    let name: String

    static func id(for screen: NSScreen) -> (String, CGDirectDisplayID)? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }
        let displayID = CGDirectDisplayID(number.uint32Value)
        if let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() {
            let string = CFUUIDCreateString(nil, uuid) as String
            return (string, displayID)
        }
        return ("display-\(displayID)", displayID)
    }

    static func current() -> [(Display, NSScreen)] {
        NSScreen.screens.compactMap { screen in
            guard let (id, displayID) = id(for: screen) else { return nil }
            return (Display(id: id, displayID: displayID, name: screen.localizedName), screen)
        }
    }
}
