import AppKit
import simd

/// A music player OpenWall can follow.
enum MusicPlayer: String {
    case appleMusic = "com.apple.Music"
    case spotify = "com.spotify.client"

    var notificationName: Notification.Name {
        switch self {
        case .appleMusic: return Notification.Name("com.apple.Music.playerInfo")
        case .spotify: return Notification.Name("com.spotify.client.PlaybackStateChanged")
        }
    }

    var displayName: String {
        switch self {
        case .appleMusic: return "Apple Music"
        case .spotify: return "Spotify"
        }
    }

    var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty
    }
}

struct NowPlaying: Equatable {
    var player: MusicPlayer
    var title: String
    var artist: String
    var isPlaying: Bool

    var key: String { "\(player.rawValue)|\(title)|\(artist)" }
}

/// Follows Apple Music and Spotify through the notifications they broadcast,
/// and turns the current album artwork into a colour palette.
@MainActor
final class MusicMonitor {
    var onNowPlayingChange: (@MainActor (NowPlaying?) -> Void)?
    var onPaletteChange: (@MainActor ([SIMD3<Float>]) -> Void)?

    private var states: [MusicPlayer: NowPlaying] = [:]
    private var lastPlaying: MusicPlayer?
    private var observers: [NSObjectProtocol] = []
    private var paletteKey: String?
    private var paletteCache: [String: [SIMD3<Float>]] = [:]
    private let scriptQueue = DispatchQueue(label: "openwall.music.applescript", qos: .utility)

    private(set) var current: NowPlaying?

    func start() {
        guard observers.isEmpty else { return }
        let center = DistributedNotificationCenter.default()
        for player in [MusicPlayer.appleMusic, .spotify] {
            observers.append(center.addObserver(forName: player.notificationName, object: nil, queue: .main) { [weak self] note in
                let info = note.userInfo ?? [:]
                Task { @MainActor in self?.handle(info, from: player) }
            })
        }
    }

    func stop() {
        observers.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        observers.removeAll()
        states.removeAll()
        current = nil
        paletteKey = nil
    }

    private func handle(_ info: [AnyHashable: Any], from player: MusicPlayer) {
        let state = info["Player State"] as? String ?? ""
        let previous = states[player]
        let title = info["Name"] as? String ?? previous?.title ?? ""
        let artist = info["Artist"] as? String ?? previous?.artist ?? ""
        let playing = state == "Playing"
        states[player] = NowPlaying(player: player, title: title, artist: artist, isPlaying: playing)
        if playing { lastPlaying = player }
        recompute()
    }

    private func recompute() {
        // Prefer the player that most recently started; otherwise any player that is playing.
        var active: NowPlaying?
        if let lastPlaying, let state = states[lastPlaying], state.isPlaying {
            active = state
        } else {
            active = states.values.first { $0.isPlaying }
        }
        let next = active ?? states.values.first
        guard next != current else { return }
        current = next
        onNowPlayingChange?(next)
        if let next, next.isPlaying { refreshPalette(for: next) }
    }

    private func refreshPalette(for track: NowPlaying) {
        let key = track.key
        guard key != paletteKey else { return }
        paletteKey = key
        if let cached = paletteCache[key] {
            onPaletteChange?(cached)
            return
        }
        let player = track.player
        scriptQueue.async { [weak self] in
            // Give the player a moment to update its artwork for the new track.
            Thread.sleep(forTimeInterval: 0.4)
            guard let image = MusicMonitor.fetchArtwork(from: player) else { return }
            let palette = ColorPalette.extract(from: image)
            guard !palette.isEmpty else { return }
            Task { @MainActor in
                guard let self else { return }
                self.paletteCache[key] = palette
                if self.paletteKey == key { self.onPaletteChange?(palette) }
            }
        }
    }

    /// Asks the player for the current artwork with AppleScript (needs the
    /// Automation permission the first time). Never launches a player that isn't running.
    nonisolated static func fetchArtwork(from player: MusicPlayer) -> NSImage? {
        guard player.isRunning else { return nil }
        let source: String
        switch player {
        case .appleMusic:
            source = "tell application id \"com.apple.Music\" to get raw data of artwork 1 of current track"
        case .spotify:
            source = "tell application id \"com.spotify.client\" to get artwork url of current track"
        }
        var error: NSDictionary?
        guard let result = NSAppleScript(source: source)?.executeAndReturnError(&error) else {
            if let error { NSLog("OpenWall: artwork script failed: \(error)") }
            return nil
        }
        switch player {
        case .appleMusic:
            return NSImage(data: result.data)
        case .spotify:
            guard let string = result.stringValue, let url = URL(string: string),
                  let data = try? Data(contentsOf: url)
            else { return nil }
            return NSImage(data: data)
        }
    }
}

/// Picks the dominant colours of an image with k-means++.
enum ColorPalette {
    static let fallback: [SIMD3<Float>] = [
        SIMD3(0.98, 0.42, 0.48),
        SIMD3(0.99, 0.72, 0.38),
        SIMD3(0.40, 0.34, 0.96),
        SIMD3(0.18, 0.78, 0.90),
        SIMD3(0.82, 0.34, 0.86),
    ]

    static func extract(from image: NSImage, count k: Int = 5) -> [SIMD3<Float>] {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
        let side = 40
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return [] }

        let points: [SIMD3<Float>] = stride(from: 0, to: bytes.count, by: 4).map {
            SIMD3(Float(bytes[$0]), Float(bytes[$0 + 1]), Float(bytes[$0 + 2])) / 255
        }
        guard let first = points.randomElement() else { return [] }

        // k-means++ seeding.
        var centers = [first]
        while centers.count < k {
            let distances = points.map { p in centers.map { simd_distance_squared(p, $0) }.min() ?? 0 }
            let total = distances.reduce(0, +)
            guard total > 0 else { break }
            var target = Float.random(in: 0..<total)
            var chosen = points.count - 1
            for (index, distance) in distances.enumerated() {
                target -= distance
                if target <= 0 { chosen = index; break }
            }
            centers.append(points[chosen])
        }

        var assignment = [Int](repeating: 0, count: points.count)
        var counts = [Int](repeating: 0, count: centers.count)
        for _ in 0..<12 {
            for (i, p) in points.enumerated() {
                var best = 0
                var bestDistance = Float.greatestFiniteMagnitude
                for (c, center) in centers.enumerated() {
                    let d = simd_distance_squared(p, center)
                    if d < bestDistance { bestDistance = d; best = c }
                }
                assignment[i] = best
            }
            var sums = [SIMD3<Float>](repeating: .zero, count: centers.count)
            counts = [Int](repeating: 0, count: centers.count)
            for (i, p) in points.enumerated() {
                sums[assignment[i]] += p
                counts[assignment[i]] += 1
            }
            for c in centers.indices where counts[c] > 0 {
                centers[c] = sums[c] / Float(counts[c])
            }
        }

        var result = centers.indices
            .sorted { counts[$0] > counts[$1] }
            .map { vivid(centers[$0]) }
        while result.count < k { result.append(result.last ?? fallback[result.count]) }
        return Array(result.prefix(k))
    }

    /// Lifts very dark or washed-out colours a little so gradients don't look muddy.
    private static func vivid(_ c: SIMD3<Float>) -> SIMD3<Float> {
        let maxC = max(c.x, max(c.y, c.z))
        let minC = min(c.x, min(c.y, c.z))
        var color = c
        if maxC < 0.25 { color += SIMD3(repeating: 0.25 - maxC) }
        let gray = SIMD3<Float>(repeating: (color.x + color.y + color.z) / 3)
        let saturation = maxC > 0 ? (maxC - minC) / maxC : 0
        let boost: Float = saturation < 0.35 ? 1.25 : 1.1
        color = gray + (color - gray) * boost
        return simd_clamp(color, SIMD3(repeating: 0), SIMD3(repeating: 1))
    }
}

/// Values every animated wallpaper can read: the music palette and the cursor setting.
/// Written and read on the main thread only.
enum ShaderInputs {
    static var palette: [SIMD3<Float>] = ColorPalette.fallback
    static var reactsToCursor = true
}
