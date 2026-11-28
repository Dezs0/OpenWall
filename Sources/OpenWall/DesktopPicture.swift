import AppKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// Keeps the system desktop picture in sync with OpenWall's wallpaper by
/// setting a still frame of it. macOS shows the desktop picture behind the
/// lock screen and login window, and in Mission Control, so those match the
/// live wallpaper. The user's original pictures are restored when OpenWall
/// stops managing a display.
@MainActor
final class DesktopPictureSync {
    private var applied: [String: WallpaperSource] = [:]
    private var pending: [String: Task<Void, Never>] = [:]
    private let originalsKey = "originalDesktopPictures"

    private var folder: URL {
        LibraryStore.folder.appendingPathComponent("Desktop", isDirectory: true)
    }

    /// Call whenever what a display shows changes. Work is debounced per display.
    func update(displayID: String, screen: NSScreen, source: WallpaperSource?) {
        guard applied[displayID] != source else { return }
        pending[displayID]?.cancel()
        pending[displayID] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled, let self else { return }
            if let source {
                await self.apply(source, displayID: displayID, screen: screen)
            } else {
                self.restore(displayID: displayID, screen: screen)
            }
        }
    }

    /// Puts back the pictures the user had before OpenWall changed them.
    func restoreAll(screens: [(String, NSScreen)]) {
        for (id, screen) in screens {
            pending[id]?.cancel()
            restore(displayID: id, screen: screen)
        }
    }

    // MARK: Private

    private func apply(_ source: WallpaperSource, displayID: String, screen: NSScreen) async {
        let width = Int(screen.frame.width * screen.backingScaleFactor)
        let height = Int(screen.frame.height * screen.backingScaleFactor)
        let image: CGImage?
        switch source {
        case .animated(let id):
            guard let wallpaper = AnimatedWallpaper.named(id) else { return }
            image = MetalShaders.renderStill(wallpaper, width: width, height: height)
        case .video(let url):
            image = await Self.frame(of: url, maxSize: CGSize(width: width, height: height))
        }
        guard let image, !Task.isCancelled else { return }

        rememberOriginal(displayID: displayID, screen: screen)
        do {
            let file = try write(image, displayID: displayID)
            try NSWorkspace.shared.setDesktopImageURL(file, for: screen, options: [
                .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                .allowClipping: true,
            ])
            applied[displayID] = source
        } catch {
            NSLog("OpenWall: could not set desktop picture: \(error)")
        }
    }

    private func restore(displayID: String, screen: NSScreen) {
        applied[displayID] = nil
        var originals = UserDefaults.standard.dictionary(forKey: originalsKey) as? [String: String] ?? [:]
        guard let path = originals[displayID] else { return }
        let url = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: path) {
            try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
        }
        originals[displayID] = nil
        UserDefaults.standard.set(originals, forKey: originalsKey)
    }

    private func rememberOriginal(displayID: String, screen: NSScreen) {
        var originals = UserDefaults.standard.dictionary(forKey: originalsKey) as? [String: String] ?? [:]
        guard originals[displayID] == nil,
              let current = NSWorkspace.shared.desktopImageURL(for: screen),
              !current.path.hasPrefix(folder.path)
        else { return }
        originals[displayID] = current.path
        UserDefaults.standard.set(originals, forKey: originalsKey)
    }

    /// Writes a JPEG with a new file name each time (macOS caches by path),
    /// removing the previous one for this display.
    private func write(_ image: CGImage, displayID: String) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let prefix = "\(displayID)-"
        for old in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where old.lastPathComponent.hasPrefix(prefix) {
            try? fm.removeItem(at: old)
        }
        let file = folder.appendingPathComponent("\(prefix)\(Int(Date().timeIntervalSince1970 * 1000)).jpg")
        guard let destination = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return file
    }

    private static func frame(of url: URL, maxSize: CGSize) async -> CGImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = maxSize
        let time = CMTime(seconds: 1, preferredTimescale: 600)
        return try? await generator.image(at: time).image
    }
}
