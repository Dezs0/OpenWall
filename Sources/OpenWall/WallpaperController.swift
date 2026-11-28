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

    @Published private(set) var library: [URL] = []
    @Published private(set) var thumbnails: [URL: NSImage] = [:]
    /// Display UUID → video shown on it.
    @Published private(set) var assignments: [String: URL] = [:]
    @Published private(set) var displays: [Display] = []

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
    @Published var shuffleEnabled: Bool { didSet { save(); scheduleShuffle() } }
    @Published var shuffleMinutes: Int { didSet { save(); scheduleShuffle() } }

    private var windows: [String: WallpaperWindow] = [:]
    private var powerMonitor: PowerMonitor?
    private var observers: [NSObjectProtocol] = []
    private var coverageTimer: Timer?
    private var shuffleTimer: Timer?
    private let defaults = UserDefaults.standard

    private enum Key {
        static let library = "library"
        static let assignments = "assignments"
        static let pauseOnBattery = "pauseOnBattery"
        static let pauseWhenCovered = "pauseWhenCovered"
        static let muted = "muted"
        static let fillScreen = "fillScreen"
        static let playbackRate = "playbackRate"
        static let shuffleEnabled = "shuffleEnabled"
        static let shuffleMinutes = "shuffleMinutes"
    }

    private init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            Key.pauseOnBattery: true,
            Key.pauseWhenCovered: true,
            Key.muted: true,
            Key.fillScreen: true,
            Key.playbackRate: 1.0,
            Key.shuffleEnabled: false,
            Key.shuffleMinutes: 30,
        ])
        pauseOnBattery = defaults.bool(forKey: Key.pauseOnBattery)
        pauseWhenCovered = defaults.bool(forKey: Key.pauseWhenCovered)
        muted = defaults.bool(forKey: Key.muted)
        fillScreen = defaults.bool(forKey: Key.fillScreen)
        playbackRate = defaults.double(forKey: Key.playbackRate)
        shuffleEnabled = defaults.bool(forKey: Key.shuffleEnabled)
        shuffleMinutes = defaults.integer(forKey: Key.shuffleMinutes)

        let paths = defaults.stringArray(forKey: Key.library) ?? []
        library = paths.map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        let saved = defaults.dictionary(forKey: Key.assignments) as? [String: String] ?? [:]
        assignments = saved.compactMapValues { path in
            FileManager.default.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
        }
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
        for url in panel.urls where !library.contains(url) {
            library.append(url)
            loadThumbnail(url)
        }
        save()
    }

    func remove(_ url: URL) {
        library.removeAll { $0 == url }
        thumbnails[url] = nil
        for (id, assigned) in assignments where assigned == url {
            assignments[id] = nil
            windows[id]?.stopPlayback()
        }
        save()
    }

    /// Shows `url` on one display, or on every display when `displayID` is nil.
    func apply(_ url: URL, to displayID: String?) {
        let targets = displayID.map { [$0] } ?? displays.map(\.id)
        for id in targets { assignments[id] = url }
        save()
        applyAll()
    }

    func clear(displayID: String?) {
        let targets = displayID.map { [$0] } ?? displays.map(\.id)
        for id in targets {
            assignments[id] = nil
            windows[id]?.stopPlayback()
            windows[id]?.orderOut(nil)
        }
        save()
    }

    func togglePause() {
        pausedByUser.toggle()
        applyPlaybackState()
    }

    func shuffleNow() {
        guard !library.isEmpty else { return }
        for display in displays {
            let current = assignments[display.id]
            let choices = library.count > 1 ? library.filter { $0 != current } : library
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
        if pausedByUser { return "Paused" }
        if isAsleep { return "Sleeping" }
        if pausedForBattery && pauseOnBattery { return "Paused on battery" }
        if assignments.isEmpty { return "No wallpaper set" }
        return "Playing"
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
        for display in displays {
            guard let window = windows[display.id] else { continue }
            if let url = assignments[display.id] {
                window.play(url: url, muted: muted, fill: fillScreen, rate: Float(playbackRate))
            } else {
                window.stopPlayback()
                window.orderOut(nil)
            }
        }
        applyPlaybackState()
    }

    private func applyPlaybackState() {
        let globallyPaused = pausedByUser || isAsleep || (pauseOnBattery && pausedForBattery)
        for display in displays {
            let covered = pauseWhenCovered && coveredDisplayIDs.contains(display.displayID)
            windows[display.id]?.setPaused(globallyPaused || covered, rate: Float(playbackRate))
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
        defaults.set(assignments.mapValues(\.path), forKey: Key.assignments)
        defaults.set(pauseOnBattery, forKey: Key.pauseOnBattery)
        defaults.set(pauseWhenCovered, forKey: Key.pauseWhenCovered)
        defaults.set(muted, forKey: Key.muted)
        defaults.set(fillScreen, forKey: Key.fillScreen)
        defaults.set(playbackRate, forKey: Key.playbackRate)
        defaults.set(shuffleEnabled, forKey: Key.shuffleEnabled)
        defaults.set(shuffleMinutes, forKey: Key.shuffleMinutes)
    }
}
