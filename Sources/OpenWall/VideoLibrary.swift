import AppKit
import AVFoundation
import UniformTypeIdentifiers

/// Technical details read from a video file.
struct VideoMetadata: Codable, Hashable {
    var width: Int
    var height: Int
    var duration: Double
    var frameRate: Double
    var fileSize: Int64

    var resolutionLabel: String {
        let longSide = max(width, height)
        switch longSide {
        case 7000...: return "8K"
        case 5000..<7000: return "5K"
        case 3800..<5000: return "4K"
        case 2500..<3800: return "1440p"
        case 1900..<2500: return "1080p"
        case 1200..<1900: return "720p"
        default: return "\(height)p"
        }
    }

    var durationLabel: String {
        let total = Int(duration.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    var sizeLabel: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    var frameRateLabel: String? {
        frameRate > 0 ? "\(Int(frameRate.rounded())) fps" : nil
    }
}

/// One video in the user's library.
struct VideoItem: Codable, Identifiable, Hashable {
    var url: URL
    var addedAt: Date
    var isFavorite: Bool = false
    var metadata: VideoMetadata?
    /// Set when the video was found by scanning a watched folder.
    var fromFolder: URL?

    var id: URL { url }
    var name: String { url.deletingPathExtension().lastPathComponent }
    var exists: Bool { FileManager.default.fileExists(atPath: url.path) }
}

enum LibrarySort: String, CaseIterable, Identifiable, Codable {
    case dateAdded, name, duration, resolution, size
    var id: String { rawValue }

    var title: String {
        switch self {
        case .dateAdded: return L10n.t("Date Added")
        case .name: return L10n.t("Name")
        case .duration: return L10n.t("Duration")
        case .resolution: return L10n.t("Resolution")
        case .size: return L10n.t("File Size")
        }
    }

    func sorted(_ items: [VideoItem]) -> [VideoItem] {
        switch self {
        case .dateAdded: return items.sorted { $0.addedAt > $1.addedAt }
        case .name: return items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .duration: return items.sorted { ($0.metadata?.duration ?? 0) > ($1.metadata?.duration ?? 0) }
        case .resolution:
            return items.sorted {
                ($0.metadata.map { $0.width * $0.height } ?? 0) > ($1.metadata.map { $0.width * $0.height } ?? 0)
            }
        case .size: return items.sorted { ($0.metadata?.fileSize ?? 0) > ($1.metadata?.fileSize ?? 0) }
        }
    }
}

enum VideoFiles {
    static let extensions: Set<String> = ["mp4", "mov", "m4v", "qt"]

    static func isVideo(_ url: URL) -> Bool {
        if extensions.contains(url.pathExtension.lowercased()) { return true }
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .movie)
    }

    /// Expands folders (recursively) into the video files they contain.
    static func expand(_ urls: [URL]) -> [URL] {
        var result: [URL] = []
        let fm = FileManager.default
        for url in urls {
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue {
                let enumerator = fm.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]
                )
                while let file = enumerator?.nextObject() as? URL {
                    if isVideo(file) { result.append(file.standardizedFileURL) }
                }
            } else if isVideo(url) {
                result.append(url.standardizedFileURL)
            }
        }
        return result
    }

    static func loadMetadata(for url: URL) async -> VideoMetadata? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let (size, transform, frameRate) = try? await track.load(.naturalSize, .preferredTransform, .nominalFrameRate),
              let duration = try? await asset.load(.duration)
        else { return nil }
        let oriented = size.applying(transform)
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let fileSize = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        return VideoMetadata(
            width: Int(abs(oriented.width).rounded()),
            height: Int(abs(oriented.height).rounded()),
            duration: duration.seconds.isFinite ? duration.seconds : 0,
            frameRate: Double(frameRate),
            fileSize: fileSize
        )
    }

    static func thumbnail(for url: URL, maxSize: CGSize = CGSize(width: 640, height: 360)) async -> NSImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = maxSize
        let time = CMTime(seconds: 1, preferredTimescale: 600)
        guard let result = try? await generator.image(at: time) else { return nil }
        return NSImage(cgImage: result.image, size: .zero)
    }
}

/// Saves the library as JSON in Application Support.
enum LibraryStore {
    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("OpenWall", isDirectory: true)
    }

    private static var file: URL { folder.appendingPathComponent("library.json") }

    struct Snapshot: Codable {
        var videos: [VideoItem]
        var watchedFolders: [URL]
    }

    static func load() -> Snapshot? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(Snapshot.self, from: data)
    }

    static func save(_ snapshot: Snapshot) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}

/// Calls back when the contents of a watched folder change.
final class FolderWatcher {
    private var sources: [URL: DispatchSourceFileSystemObject] = [:]
    private let onChange: (URL) -> Void

    init(onChange: @escaping (URL) -> Void) {
        self.onChange = onChange
    }

    func watch(_ folders: [URL]) {
        let wanted = Set(folders)
        for (url, source) in sources where !wanted.contains(url) {
            source.cancel()
            sources[url] = nil
        }
        for url in folders where sources[url] == nil {
            let fd = open(url.path, O_EVTONLY)
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .rename, .delete],
                queue: .main
            )
            source.setEventHandler { [weak self] in self?.onChange(url) }
            source.setCancelHandler { close(fd) }
            source.resume()
            sources[url] = source
        }
    }

    deinit {
        sources.values.forEach { $0.cancel() }
    }
}
