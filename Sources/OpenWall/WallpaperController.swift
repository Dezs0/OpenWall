import AppKit
import AVFoundation
import Combine
import ServiceManagement
import UniformTypeIdentifiers

/// Owns the wallpaper windows, the video library and the user's settings.
@MainActor
final class WallpaperController: ObservableObject {
    static let shared = WallpaperController()

    // MARK: Library and assignments

    /// The user's own video files.
    @Published private(set) var videos: [VideoItem] = []
    @Published private(set) var watchedFolders: [URL] = []
    @Published private(set) var thumbnails: [URL: NSImage] = [:]
    /// Display UUID → what it shows.
    @Published private(set) var assignments: [String: WallpaperSource] = [:]
    @Published private(set) var displays: [Display] = []

    // MARK: State

    @Published private(set) var pausedByUser = false
    @Published private(set) var pausedForBattery = false
    @Published private(set) var coveredDisplayIDs: Set<CGDirectDisplayID> = []
    @Published private(set) var isAsleep = false
    @Published private(set) var isScreenLocked = false
    @Published private(set) var isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Published private(set) var isHot = false
    @Published var launchAtLoginError: String?
    /// The track Music Sync is following, if any.
    @Published private(set) var nowPlaying: NowPlaying?
    /// True while Music Sync has replaced the wallpaper with the album-colour gradient.
    @Published private(set) var musicActive = false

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
    @Published var shuffleOnlyFavorites: Bool { didSet { save() } }
    @Published var pauseInLowPowerMode: Bool { didSet { save(); applyPlaybackState() } }
    @Published var pauseWhenHot: Bool { didSet { save(); applyPlaybackState() } }
    @Published var librarySort: LibrarySort { didSet { save() } }
    @Published var musicSyncEnabled: Bool { didSet { save(); updateMusicSync() } }
    @Published var syncDesktopPicture: Bool { didSet { save(); desktopPictureSettingChanged() } }
    @Published var reactsToCursor: Bool { didSet { save(); ShaderInputs.reactsToCursor = reactsToCursor } }

    private var windows: [String: WallpaperWindow] = [:]
    private var powerMonitor: PowerMonitor?
    private var observers: [NSObjectProtocol] = []
    private var coverageTimer: Timer?
    private var shuffleTimer: Timer?
    private let defaults = UserDefaults.standard
    private var folderWatcher: FolderWatcher?
    private let musicMonitor = MusicMonitor()
    private let desktopPicture = DesktopPictureSync()
    private var screens: [String: NSScreen] = [:]
    private var musicRestoreTask: Task<Void, Never>?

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
        static let shuffleOnlyFavorites = "shuffleOnlyFavorites"
        static let pauseInLowPowerMode = "pauseInLowPowerMode"
        static let pauseWhenHot = "pauseWhenHot"
        static let librarySort = "librarySort"
        static let musicSyncEnabled = "musicSyncEnabled"
        static let reactsToCursor = "reactsToCursor"
        static let syncDesktopPicture = "syncDesktopPicture"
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
            Key.shuffleOnlyFavorites: false,
            Key.pauseInLowPowerMode: true,
            Key.pauseWhenHot: true,
            Key.librarySort: LibrarySort.dateAdded.rawValue,
            Key.musicSyncEnabled: false,
            Key.reactsToCursor: true,
            Key.syncDesktopPicture: true,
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
        shuffleOnlyFavorites = defaults.bool(forKey: Key.shuffleOnlyFavorites)
        pauseInLowPowerMode = defaults.bool(forKey: Key.pauseInLowPowerMode)
        pauseWhenHot = defaults.bool(forKey: Key.pauseWhenHot)
        librarySort = LibrarySort(rawValue: defaults.string(forKey: Key.librarySort) ?? "") ?? .dateAdded
        musicSyncEnabled = defaults.bool(forKey: Key.musicSyncEnabled)
        reactsToCursor = defaults.bool(forKey: Key.reactsToCursor)
        syncDesktopPicture = defaults.bool(forKey: Key.syncDesktopPicture)
        ShaderInputs.reactsToCursor = reactsToCursor

        if let snapshot = LibraryStore.load() {
            videos = snapshot.videos.filter(\.exists)
            watchedFolders = snapshot.watchedFolders
        } else {
            // Migrate the v0.1 list of paths.
            let paths = defaults.stringArray(forKey: Key.library) ?? []
            videos = paths.map { URL(fileURLWithPath: $0) }
                .filter { FileManager.default.fileExists(atPath: $0.path) }
                .map { VideoItem(url: $0, addedAt: Date()) }
        }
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

        let distributed = DistributedNotificationCenter.default()
        observers.append(distributed.addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.setLocked(true) }
        })
        observers.append(distributed.addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.setLocked(false) }
        })
        observers.append(center.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshSystemState() }
        })
        observers.append(center.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshSystemState() }
        })
        refreshSystemState()

        folderWatcher = FolderWatcher { [weak self] folder in
            Task { @MainActor in self?.rescan(folder) }
        }
        folderWatcher?.watch(watchedFolders)
        watchedFolders.forEach(rescan)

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

        musicMonitor.onNowPlayingChange = { [weak self] track in
            self?.nowPlayingChanged(track)
        }
        musicMonitor.onPaletteChange = { palette in
            ShaderInputs.palette = palette
        }
        updateMusicSync()

        scheduleShuffle()
        videos.forEach(prepare)
    }

    func stop() {
        coverageTimer?.invalidate()
        shuffleTimer?.invalidate()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        observers.removeAll()
        musicMonitor.stop()
        windows.values.forEach { $0.tearDown() }
        windows.removeAll()
    }

    // MARK: Desktop picture

    private func desktopPictureSettingChanged() {
        if syncDesktopPicture {
            applyAll()
        } else {
            desktopPicture.restoreAll(screens: screens.map { ($0.key, $0.value) })
        }
    }

    // MARK: Music Sync

    private func updateMusicSync() {
        if musicSyncEnabled {
            musicMonitor.start()
        } else {
            musicMonitor.stop()
            nowPlaying = nil
            setMusicActive(false)
        }
    }

    private func nowPlayingChanged(_ track: NowPlaying?) {
        nowPlaying = track
        musicRestoreTask?.cancel()
        if let track, track.isPlaying {
            setMusicActive(true)
        } else {
            // Wait a moment so skipping tracks or a short pause doesn't flicker the wallpaper.
            musicRestoreTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                guard !Task.isCancelled else { return }
                self?.setMusicActive(false)
            }
        }
    }

    private func setMusicActive(_ active: Bool) {
        guard active != musicActive else { return }
        musicActive = active
        applyAll()
    }

    /// What a display actually shows right now (Music Sync can override the user's choice).
    private func effectiveSource(for displayID: String) -> WallpaperSource? {
        if musicActive { return .animated(AnimatedWallpaper.music.id) }
        return assignments[displayID]
    }

    // MARK: Library

    func showImportPanel() {
        let panel = NSOpenPanel()
        panel.title = L10n.t("Import Videos…")
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie, .folder]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        importVideos(panel.urls)
    }

    func showAddFolderPanel() {
        let panel = NSOpenPanel()
        panel.title = L10n.t("Add Folder…")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        addWatchedFolder(folder)
    }

    /// Adds files (and the videos inside any folders) to the library.
    /// Returns how many new videos were added.
    @discardableResult
    func importVideos(_ urls: [URL], fromFolder folder: URL? = nil) -> Int {
        let known = Set(videos.map(\.url))
        let new = VideoFiles.expand(urls).filter { !known.contains($0) }
        guard !new.isEmpty else { return 0 }
        let now = Date()
        let items = new.map { VideoItem(url: $0, addedAt: now, fromFolder: folder) }
        videos.append(contentsOf: items)
        items.forEach(prepare)
        save()
        return items.count
    }

    func addWatchedFolder(_ folder: URL) {
        let folder = folder.standardizedFileURL
        guard !watchedFolders.contains(folder) else { return }
        watchedFolders.append(folder)
        folderWatcher?.watch(watchedFolders)
        rescan(folder)
        save()
    }

    func removeWatchedFolder(_ folder: URL) {
        watchedFolders.removeAll { $0 == folder }
        folderWatcher?.watch(watchedFolders)
        for item in videos where item.fromFolder == folder {
            remove(item.url)
        }
        save()
    }

    private func rescan(_ folder: URL) {
        // Drop videos that were deleted from the folder, then pick up new ones.
        for item in videos where item.fromFolder == folder && !item.exists {
            remove(item.url)
        }
        importVideos([folder], fromFolder: folder)
    }

    func toggleFavorite(_ url: URL) {
        guard let index = videos.firstIndex(where: { $0.url == url }) else { return }
        videos[index].isFavorite.toggle()
        save()
    }

    func video(for url: URL) -> VideoItem? {
        videos.first { $0.url == url }
    }

    func remove(_ url: URL) {
        videos.removeAll { $0.url == url }
        thumbnails[url] = nil
        for (id, source) in assignments where source == .video(url) {
            assignments[id] = nil
            windows[id]?.clear()
        }
        save()
    }

    /// Loads the thumbnail and, if missing, the metadata of a video.
    private func prepare(_ item: VideoItem) {
        let url = item.url
        if thumbnails[url] == nil {
            Task {
                if let image = await VideoFiles.thumbnail(for: url) {
                    thumbnails[url] = image
                }
            }
        }
        if item.metadata == nil {
            Task {
                guard let metadata = await VideoFiles.loadMetadata(for: url),
                      let index = videos.firstIndex(where: { $0.url == url })
                else { return }
                videos[index].metadata = metadata
                save()
            }
        }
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
        let candidates = shuffleOnlyFavorites ? videos.filter(\.isFavorite) : videos
        var pool: [WallpaperSource] = candidates.map { .video($0.url) }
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
        if pausedByUser { return L10n.t("Paused") }
        if isAsleep || isScreenLocked { return L10n.t("Sleeping") }
        if pausedForBattery && pauseOnBattery { return L10n.t("Paused on battery") }
        if isLowPowerMode && pauseInLowPowerMode { return L10n.t("Paused: Low Power Mode") }
        if isHot && pauseWhenHot { return L10n.t("Paused: Mac is hot") }
        if musicActive, let nowPlaying {
            return "♪ " + [nowPlaying.title, nowPlaying.artist].filter { !$0.isEmpty }.joined(separator: " — ")
        }
        if assignments.isEmpty { return L10n.t("No wallpaper set") }
        let names = Set(assignments.values.map(\.displayName)).sorted()
        return L10n.f("Playing %@", names.joined(separator: ", "))
    }

    // MARK: Private

    private func rebuildWindows() {
        let current = Display.current()
        displays = current.map(\.0)
        screens = Dictionary(current.map { ($0.0.id, $0.1) }, uniquingKeysWith: { first, _ in first })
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
            if let source = effectiveSource(for: display.id) {
                window.show(source, options: options)
            } else if window.source != nil {
                window.clear()
            }
            // Music Sync is temporary, so it never touches the desktop picture.
            if syncDesktopPicture, !musicActive, let screen = screens[display.id] {
                desktopPicture.update(displayID: display.id, screen: screen, source: assignments[display.id])
            }
        }
        applyPlaybackState()
    }

    private func applyPlaybackState() {
        let options = self.options
        let globallyPaused = pausedByUser || isAsleep || isScreenLocked
            || (pauseOnBattery && pausedForBattery)
            || (pauseInLowPowerMode && isLowPowerMode)
            || (pauseWhenHot && isHot)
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

    private func setLocked(_ locked: Bool) {
        isScreenLocked = locked
        applyPlaybackState()
    }

    private func refreshSystemState() {
        let info = ProcessInfo.processInfo
        isLowPowerMode = info.isLowPowerModeEnabled
        isHot = info.thermalState == .serious || info.thermalState == .critical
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

    private func save() {
        LibraryStore.save(LibraryStore.Snapshot(videos: videos, watchedFolders: watchedFolders))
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
        defaults.set(shuffleOnlyFavorites, forKey: Key.shuffleOnlyFavorites)
        defaults.set(pauseInLowPowerMode, forKey: Key.pauseInLowPowerMode)
        defaults.set(pauseWhenHot, forKey: Key.pauseWhenHot)
        defaults.set(librarySort.rawValue, forKey: Key.librarySort)
        defaults.set(musicSyncEnabled, forKey: Key.musicSyncEnabled)
        defaults.set(reactsToCursor, forKey: Key.reactsToCursor)
        defaults.set(syncDesktopPicture, forKey: Key.syncDesktopPicture)
    }
}
