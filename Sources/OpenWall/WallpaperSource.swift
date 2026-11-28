import Foundation

/// What a display shows: a built-in animated wallpaper or a video file.
enum WallpaperSource: Hashable {
    case animated(String)
    case video(URL)

    /// Compact string form used in UserDefaults.
    var encoded: String {
        switch self {
        case .animated(let id): return "anim:" + id
        case .video(let url): return "video:" + url.path
        }
    }

    init?(encoded: String) {
        if encoded.hasPrefix("anim:") {
            let id = String(encoded.dropFirst("anim:".count))
            guard AnimatedWallpaper.named(id) != nil else { return nil }
            self = .animated(id)
        } else if encoded.hasPrefix("video:") {
            let path = String(encoded.dropFirst("video:".count))
            guard FileManager.default.fileExists(atPath: path) else { return nil }
            self = .video(URL(fileURLWithPath: path))
        } else if FileManager.default.fileExists(atPath: encoded) {
            // Settings saved by v0.1 stored a bare file path.
            self = .video(URL(fileURLWithPath: encoded))
        } else {
            return nil
        }
    }

    var displayName: String {
        switch self {
        case .animated(let id): return AnimatedWallpaper.named(id)?.name ?? id
        case .video(let url): return url.deletingPathExtension().lastPathComponent
        }
    }
}

struct PlaybackOptions: Equatable {
    var muted: Bool
    var fill: Bool
    var rate: Float
    var framesPerSecond: Int
    var highResolution: Bool
}
