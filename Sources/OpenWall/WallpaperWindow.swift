import AppKit
import AVFoundation
import QuartzCore

/// A borderless window that sits at desktop level (below the desktop icons)
/// on one screen and shows an animated wallpaper or a looping, silent video.
final class WallpaperWindow: NSWindow {
    private let container: NSView
    private var playerView: NSView?
    private var playerLayer: AVPlayerLayer?
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var shaderView: ShaderView?
    private(set) var source: WallpaperSource?

    init(screen: NSScreen) {
        container = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        super.init(
            contentRect: screen.frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        ignoresMouseEvents = true
        isOpaque = true
        hasShadow = false
        backgroundColor = .black
        isReleasedWhenClosed = false
        animationBehavior = .none

        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.black.cgColor
        container.autoresizingMask = [.width, .height]
        contentView = container
        setFrame(screen.frame, display: true)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func fit(to screen: NSScreen) {
        setFrame(screen.frame, display: true)
    }

    func show(_ newSource: WallpaperSource, options: PlaybackOptions) {
        if newSource != source {
            removeContent()
            switch newSource {
            case .animated(let id):
                if let wallpaper = AnimatedWallpaper.named(id) {
                    installShader(wallpaper, options: options)
                }
            case .video(let url):
                installPlayer(url)
            }
            source = newSource
        }
        apply(options)
        orderFrontRegardless()
    }

    func setPaused(_ paused: Bool, options: PlaybackOptions) {
        if let shaderView {
            shaderView.setPlaying(!paused)
        }
        if let player {
            if paused {
                player.pause()
            } else if player.rate == 0 {
                player.rate = options.rate
            }
        }
    }

    /// Stops playback and hides the window (the normal desktop picture shows again).
    func clear() {
        removeContent()
        orderOut(nil)
    }

    func tearDown() {
        removeContent()
        orderOut(nil)
        close()
    }

    // MARK: Private

    private func apply(_ options: PlaybackOptions) {
        if let shaderView {
            shaderView.preferredFramesPerSecond = options.framesPerSecond
            shaderView.highResolution = options.highResolution
            shaderView.speed = options.rate
        }
        if let player, let playerLayer {
            player.isMuted = options.muted
            playerLayer.videoGravity = options.fill ? .resizeAspectFill : .resizeAspect
            if player.rate != 0 { player.rate = options.rate }
        }
    }

    private func installShader(_ wallpaper: AnimatedWallpaper, options: PlaybackOptions) {
        guard let view = ShaderView(wallpaper: wallpaper, framesPerSecond: options.framesPerSecond) else {
            NSLog("OpenWall: could not create Metal view for \(wallpaper.id)")
            return
        }
        view.frame = container.bounds
        view.autoresizingMask = [.width, .height]
        container.addSubview(view)
        shaderView = view
    }

    private func installPlayer(_ url: URL) {
        let view = NSView(frame: container.bounds)
        let root = CALayer()
        root.backgroundColor = NSColor.black.cgColor
        view.layer = root
        view.wantsLayer = true
        view.autoresizingMask = [.width, .height]

        let layer = AVPlayerLayer()
        layer.frame = root.bounds
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        root.addSublayer(layer)

        let queue = AVQueuePlayer()
        queue.preventsDisplaySleepDuringVideoPlayback = false
        looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: url))
        layer.player = queue
        queue.play()

        container.addSubview(view)
        playerView = view
        playerLayer = layer
        player = queue
    }

    private func removeContent() {
        shaderView?.setPlaying(false)
        shaderView?.removeFromSuperview()
        shaderView = nil

        player?.pause()
        looper?.disableLooping()
        looper = nil
        player?.removeAllItems()
        player = nil
        playerLayer?.player = nil
        playerLayer = nil
        playerView?.removeFromSuperview()
        playerView = nil

        source = nil
    }
}
