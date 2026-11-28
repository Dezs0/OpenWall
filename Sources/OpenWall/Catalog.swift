import Foundation

/// One downloadable wallpaper in the community catalog (Catalog/catalog.json).
struct CatalogItem: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let author: String
    let license: String
    let video: URL
    let preview: URL?
    let source: URL?
    let tags: [String]?
}

struct Catalog: Codable {
    let version: Int
    let items: [CatalogItem]
}

enum CatalogClient {
    /// The catalog lives in the repository so anyone can contribute wallpapers by pull request.
    static let defaultURL = URL(string: "https://raw.githubusercontent.com/Dezs0/OpenWall/main/Catalog/catalog.json")!

    static var url: URL {
        if let custom = UserDefaults.standard.string(forKey: "catalogURL"), let url = URL(string: custom) {
            return url
        }
        return defaultURL
    }

    static func fetch() async throws -> [CatalogItem] {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadRevalidatingCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(Catalog.self, from: data).items
    }

    static var downloadsFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("OpenWall/Downloads", isDirectory: true)
    }

    static func localFile(for item: CatalogItem) -> URL {
        let ext = item.video.pathExtension.isEmpty ? "mp4" : item.video.pathExtension
        let safeID = item.id.replacingOccurrences(of: "/", with: "-")
        return downloadsFolder.appendingPathComponent("\(safeID).\(ext)")
    }

    /// Downloads the item's video (once) and returns the local file.
    static func download(_ item: CatalogItem) async throws -> URL {
        let destination = localFile(for: item)
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) { return destination }
        try fm.createDirectory(at: downloadsFolder, withIntermediateDirectories: true)
        let (temp, response) = try await URLSession.shared.download(from: item.video)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            try? fm.removeItem(at: temp)
            throw URLError(.badServerResponse)
        }
        try fm.moveItem(at: temp, to: destination)
        return destination
    }
}
