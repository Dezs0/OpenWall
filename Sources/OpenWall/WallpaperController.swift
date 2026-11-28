import AppKit
import AVFoundation
import Combine
import ServiceManagement
import UniformTypeIdentifiers

/// Owns the wallpaper windows, the video library, the catalog and the user's settings.
@MainActor
final class WallpaperController: ObservableObject {
    static let shared = WallpaperController()

    // MARK: Library and assignments

    /// The user's own (or downloaded) video files.
    @Published private(set) var library: [URL] = []
    @Published private(set) var thumbnails: [URL: NSImage] = [:]
    /// Display UUID → what it shows.
    @Published private(set) var assignments: [String: WallpaperSource] = [:]
    @Published private(set) var displays: [Display] = []

    // MARK: Catalog

    enum CatalogState: Equatable {
        case idle, loading, loaded, failed(String)
    }

    @Published private(set) var catalogItems: [CatalogItem] = []
    @Published private(set) var catalogState: CatalogState = .idle
    @Published private(set) var downloading: Set<String> = []
    @Published private(set) var downloadError: String?

    // MARK: State

    @Published private(set) var pausedByUser = false
    @Published private(set) var pausedForBattery = false
    @Published private(set) var coveredDisplayIDs: Set<CGDirectDisplayID> = []
    @Published private(set) var isAsleep = false
    @Published var launchAtLoginError: String?

    // MARK: Settings

    @Published var pauseOnBattery: Bool { didSet { save(); applyPlaybackState() } }
    @Published var pauseWhenCovered: Bool { didSet { save(); refreshCoverage() } }
    @Published var muted: Bool { didSet { save(); applyAll() } }
    @Published var fillScreen: Bool { didSet { save(); applyAll() } }
    @Published var playbackRate: Double { didSet { save(); applyAll() } }
    @Published var framesPerSecond: Int { didSet { save(); applyAll() } }
    @Published var highResolutionAnimations: Bool { didSet { save(); applyAll() } }
    @Published var shuffleEnabled: Bool { didSet { save(); scheduleShuffle() } }
    @Published var shuffleMinutes: Int { didSet { save(); scheduleShuffle() } }
    @Published var shuffleIncludesAnimated: Bool { didSet { save() } }

    private var windows: [String: WallpaperWindow] = [:]
    private var powerMonitor: PowerMonitor?
    private var observers: [NSObjectProtocol] = []
    private var coverageTimer: Timer?
    private var shuffleTimer: Timer?
    private let defaults = UserDefaults.standard

    private enum Key {
        static let library = "library"
        static let assignments = "assignments"
        static let hasLaunched = "hasLaunched"
        static let pauseOnBattery = "pauseOnBattery"
        static let pauseWhenCovered = "pauseWhenCovered"
        static let muted = "muted"
        static let fillScreen = "fillScreen"
        static let playbackRate = "playbackRate"
        static let framesPerSecond = "framesPerSecond"
        static let highResolutionAnimations = "highResolutionAnimations"
        static let shuffleEnabled = "shuffleEnabled"
        static let shuffleMinutes = "shuffleMinutes"
        static let shuffleIncludesAnimated = "shuffleIncludesAnimated"
    }

    private init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            Key.pauseOnBattery: true,
            Key.pauseWhenCovered: true,
            Key.muted: true,
            Key.fillScreen: true,
            Key.playbackRate: 1.0,
            Key.framesPerSecond: 30,
            Key.highResolutionAnimations: false,
            Key.shuffleEnabled: false,
            Key.shuffleMinutes: 30,
            Key.shuffleIncludesAnimated: true,
        ])
        pauseOnBattery = defaults.bool(forKey: Key.pauseOnBattery)
        pauseWhenCovered = defaults.bool(forKey: Key.pauseWhenCovered)
        muted = defaults.bool(forKey: Key.muted)
        fillScreen = defaults.bool(forKey: Key.fillScreen)
        playbackRate = defaults.double(forKey: Key.playbackRate)
        framesPerSecond = defaults.integer(forKey: Key.framesPerSecond)
        highResolutionAnimations = defaults.bool(forKey: Key.highResolutionAnimations)
        shuffleEnabled = defaults.bool(forKey: Key.shuffleEnabled)
        shuffleMinutes = defaults.integer(forKey: Key.shuffleMinutes)
        shuffleIncludesAnimated = defaults.bool(forKey: Key.shuffleIncludesAnimated)

        let paths = defaults.stringArray(forKey: Key.library) ?? []
        library = paths.map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        let saved = defaults.dictionary(forKey: Key.assignments) as? [String: String] ?? [:]
        assignments = saved.compactMapValues(WallpaperSource.init(encoded:))
    }

    var options: PlaybackOptions {
        PlaybackOptions(
            muted: muted,
            fill: fillScreen,
            rate: Float(playbackRate),
            framesPerSecond: framesPerSecond,
            highResolution: highResolutionAnimations
        )
    }

    // MARK: Lifecycle

    func start() {
        powerMonitor = PowerMonitor { [weak self] onBattery in
            Task { @MainActor in self?.powerChanged(onBattery: onBattery) }
        }
        pausedForBattery = powerMonitor?.isOnBattery ?? false

        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter

        observers.append(center.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.rebuildWindows() }
        })
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.setAsleep(true) }
            })
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.setAsleep(false)
                    self?.rebuildWindows()
                }
            })
        }
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshCoverage() }
            })
        }

        coverageTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshCoverage() }
        }

        rebuildWindows()

        // First launch: show an animated wallpaper right away.
        if !defaults.bool(forKey: Key.hasLaunched) {
            defaults.set(true, forKey: Key.hasLaunched)
            if assignments.isEmpty, let first = AnimatedWallpaper.all.first {
                apply(.animated(first.id), to: nil)
            }
        }

        scheduleShuffle()
        library.forEach(loadThumbnail)
    }

    func stop() {
        coverageTimer?.invalidate()
        shuffleTimer?.invalidate()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
        windows.values.forEach { $0.tearDown() }
        windows.removeAll()
    }

    // MARK: Library

    func addVideos() {
        let panel = NSOpenPanel()
        panel.title = "Add videos to OpenWall"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        panel.urls.forEach(addToLibrary)
        save()
    }

    private func addToLibrary(_ url: URL) {
        guard !library.contains(url) else { return }
        library.append(url)
        loadThumbnail(url)
    }

    func remove(_ url: URL) {
        library.removeAll { $0 == url }
        thumbnails[url] = nil
        for (id, source) in assignments where source == .video(url) {
            assignments[id] = nil
            windows[id]?.clear()
        }
        save()
    }

    /// Shows `source` on one display, or on every display when `displayID` is nil.
    func apply(_ source: WallpaperSource, to displayID: String?) {
        let targets = displayID.map { [$0] } ?? displays.map(\.id)
        for id in targets { assignments[id] = source }
        save()
        applyAll()
    }

    func clear(displayID: String?) {
        let targets = displayID.map { [$0] } ?? displays.map(\.id)
        for id in targets {
            assignments[id] = nil
            windows[id]?.clear()
        }
        save()
    }

    func isShowing(_ source: WallpaperSource, on displayID: String?) -> Bool {
        if let displayID { return assignments[displayID] == source }
        return assignments.values.contains(source)
    }

    func togglePause() {
        pausedByUser.toggle()
        applyPlaybackState()
    }

    func shuffleNow() {
        var pool: [WallpaperSource] = library.map { .video($0) }
        if shuffleIncludesAnimated || pool.isEmpty {
            pool += AnimatedWallpaper.all.map { .animated($0.id) }
        }
        for display in displays {
            let current = assignments[display.id]
            let choices = pool.count > 1 ? pool.filter { $0 != current } : pool
            if let pick = choices.randomElement() { assignments[display.id] = pick }
        }
        save()
        applyAll()
    }

    // MARK: Catalog

    func loadCatalog(force: Bool = false) {
        if catalogState == .loading { return }
        if !force, catalogState == .loaded { return }
        catalogState = .loading
        Task {
            do {
                catalogItems = try await CatalogClient.fetch()
                catalogState = .loaded
            } catch {
                catalogState = .failed(error.localizedDescription)
            }
        }
    }

    func isDownloaded(_ item: CatalogItem) -> Bool {
        FileManager.default.fileExists(atPath: CatalogClient.localFile(for: item).path)
    }

    /// Downloads a catalog video if needed, adds it to the library and applies it.
    func applyCatalogItem(_ item: CatalogItem, to displayID: String?) {
        guard !downloading.contains(item.id) else { return }
        downloading.insert(item.id)
        downloadError = nil
        Task {
            defer { downloading.remove(item.id) }
            do {
                let file = try await CatalogClient.download(item)
                addToLibrary(file)
                apply(.video(file), to: displayID)
            } catch {
                downloadError = "Couldn't download “\(item.title)”: \(error.localizedDescription)"
            }
        }
    }

    // MARK: Launch at login

    var launchesAtLogin: Bool {
        SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginError = nil
        } catch {
            launchAtLoginError = "Only works when OpenWall runs from OpenWall.app (\(error.localizedDescription))."
        }
        objectWillChange.send()
    }

    // MARK: Status

    var statusText: String {
        if pausedByUser { return "Paused" }
        if isAsleep { return "Sleeping" }
        if pausedForBattery && pauseOnBattery { return "Paused on battery" }
        if assignments.isEmpty { return "No wallpaper set" }
        let names = Set(assignments.values.map(\.displayName)).sorted()
        return "Playing " + names.joined(separator: ", ")
    }

    // MARK: Private

    private func rebuildWindows() {
        let current = Display.current()
        displays = current.map(\.0)
        let liveIDs = Set(displays.map(\.id))

        for (id, window) in windows where !liveIDs.contains(id) {
            window.tearDown()
            windows[id] = nil
        }
        for (display, screen) in current {
            if let window = windows[display.id] {
                window.fit(to: screen)
            } else {
                windows[display.id] = WallpaperWindow(screen: screen)
            }
        }
        applyAll()
        refreshCoverage()
    }

    private func applyAll() {
        let options = self.options
        for display in displays {
            guard let window = windows[display.id] else { continue }
            if let source = assignments[display.id] {
                window.show(source, options: options)
            } else if window.source != nil {
                window.clear()
            }
        }
        applyPlaybackState()
    }

    private func applyPlaybackState() {
        let options = self.options
        let globallyPaused = pausedByUser || isAsleep || (pauseOnBattery && pausedForBattery)
        for display in displays {
            let covered = pauseWhenCovered && coveredDisplayIDs.contains(display.displayID)
            windows[display.id]?.setPaused(globallyPaused || covered, options: options)
        }
    }

    private func refreshCoverage() {
        let covered = pauseWhenCovered
            ? CoverageDetector.coveredDisplays(among: displays.map(\.displayID))
            : []
        if covered != coveredDisplayIDs {
            coveredDisplayIDs = covered
        }
        applyPlaybackState()
    }

    private func powerChanged(onBattery: Bool) {
        pausedForBattery = onBattery
        applyPlaybackState()
    }

    private func setAsleep(_ asleep: Bool) {
        isAsleep = asleep
        applyPlaybackState()
    }

    private func scheduleShuffle() {
        shuffleTimer?.invalidate()
        shuffleTimer = nil
        guard shuffleEnabled, shuffleMinutes > 0 else { return }
        let interval = TimeInterval(shuffleMinutes * 60)
        shuffleTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.shuffleNow() }
        }
    }

    private func loadThumbnail(_ url: URL) {
        guard thumbnails[url] == nil else { return }
        Task {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 320, height: 180)
            let time = CMTime(seconds: 1, preferredTimescale: 600)
            if let result = try? await generator.image(at: time) {
                thumbnails[url] = NSImage(cgImage: result.image, size: .zero)
            }
        }
    }

    private func save() {
        defaults.set(library.map(\.path), forKey: Key.library)
        defaults.set(assignments.mapValues(\.encoded), forKey: Key.assignments)
        defaults.set(pauseOnBattery, forKey: Key.pauseOnBattery)
        defaults.set(pauseWhenCovered, forKey: Key.pauseWhenCovered)
        defaults.set(muted, forKey: Key.muted)
        defaults.set(fillScreen, forKey: Key.fillScreen)
        defaults.set(playbackRate, forKey: Key.playbackRate)
        defaults.set(framesPerSecond, forKey: Key.framesPerSecond)
        defaults.set(highResolutionAnimations, forKey: Key.highResolutionAnimations)
        defaults.set(shuffleEnabled, forKey: Key.shuffleEnabled)
        defaults.set(shuffleMinutes, forKey: Key.shuffleMinutes)
        defaults.set(shuffleIncludesAnimated, forKey: Key.shuffleIncludesAnimated)
    }
}
