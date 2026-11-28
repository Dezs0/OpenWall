import AppKit
import AVFoundation
import QuartzCore

/// A borderless window that sits at desktop level (below the desktop icons)
/// on one screen and plays a looping, silent video.
final class WallpaperWindow: NSWindow {
    private let playerLayer = AVPlayerLayer()
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private(set) var videoURL: URL?

    init(screen: NSScreen) {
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

        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        let root = CALayer()
        root.backgroundColor = NSColor.black.cgColor
        view.layer = root
        view.wantsLayer = true

        playerLayer.frame = root.bounds
        playerLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        playerLayer.videoGravity = .resizeAspectFill
        root.addSublayer(playerLayer)

        contentView = view
        setFrame(screen.frame, display: true)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func fit(to screen: NSScreen) {
        setFrame(screen.frame, display: true)
    }

    func play(url: URL, muted: Bool, fill: Bool, rate: Float) {
        if url != videoURL {
            stopPlayback()
            let item = AVPlayerItem(url: url)
            let queue = AVQueuePlayer()
            queue.isMuted = muted
            queue.preventsDisplaySleepDuringVideoPlayback = false
            queue.actionAtItemEnd = .advance
            looper = AVPlayerLooper(player: queue, templateItem: item)
            playerLayer.player = queue
            player = queue
            videoURL = url
        }
        player?.isMuted = muted
        playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        player?.rate = rate
        orderFrontRegardless()
    }

    func setPaused(_ paused: Bool, rate: Float) {
        guard let player else { return }
        if paused {
            player.pause()
        } else if player.rate == 0 {
            player.rate = rate
        }
    }

    func stopPlayback() {
        player?.pause()
        looper?.disableLooping()
        looper = nil
        player?.removeAllItems()
        player = nil
        playerLayer.player = nil
        videoURL = nil
    }

    func tearDown() {
        stopPlayback()
        orderOut(nil)
        close()
    }
}
