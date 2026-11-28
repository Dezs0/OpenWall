import AppKit
import AVFoundation
import SwiftUI

// MARK: - Live previews

/// An animated wallpaper preview. Shows a still frame until `playing` is true.
struct AnimatedPreview: NSViewRepresentable {
    let wallpaper: AnimatedWallpaper
    var playing: Bool

    func makeNSView(context: Context) -> NSView {
        guard let view = ShaderView(wallpaper: wallpaper, framesPerSecond: 30) else {
            let fallback = NSView()
            fallback.wantsLayer = true
            fallback.layer?.backgroundColor = NSColor.black.cgColor
            return fallback
        }
        view.highResolution = true
        if playing { view.setPlaying(true) } else { view.showStill() }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let view = nsView as? ShaderView else { return }
        if playing { view.setPlaying(true) } else { view.showStill() }
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: ()) {
        (nsView as? ShaderView)?.setPlaying(false)
    }
}

/// A silent, looping video preview used while hovering a card.
struct VideoLoopPreview: NSViewRepresentable {
    let url: URL

    final class PlayerView: NSView {
        private let playerLayer = AVPlayerLayer()
        private var player: AVQueuePlayer?
        private var looper: AVPlayerLooper?

        init(url: URL) {
            super.init(frame: .zero)
            let root = CALayer()
            root.backgroundColor = NSColor.black.cgColor
            layer = root
            wantsLayer = true
            playerLayer.videoGravity = .resizeAspectFill
            playerLayer.frame = root.bounds
            playerLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            root.addSublayer(playerLayer)

            let queue = AVQueuePlayer()
            queue.isMuted = true
            looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: url))
            playerLayer.player = queue
            player = queue
            queue.play()
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        func stop() {
            player?.pause()
            looper?.disableLooping()
            player?.removeAllItems()
            playerLayer.player = nil
            player = nil
            looper = nil
        }
    }

    func makeNSView(context: Context) -> PlayerView { PlayerView(url: url) }
    func updateNSView(_ nsView: PlayerView, context: Context) {}
    static func dismantleNSView(_ nsView: PlayerView, coordinator: ()) { nsView.stop() }
}

// MARK: - Cards

/// A 16:9 gallery card with hover preview, badges and a "Set as Wallpaper" button.
struct WallpaperCard<Preview: View>: View {
    @EnvironmentObject private var controller: WallpaperController
    let source: WallpaperSource
    let title: String
    var subtitle: String?
    var badges: [String] = []
    var isFavorite = false
    let targetDisplay: String?
    let preview: (_ hovering: Bool) -> Preview

    @State private var hovering = false

    init(
        source: WallpaperSource,
        title: String,
        subtitle: String? = nil,
        badges: [String] = [],
        isFavorite: Bool = false,
        targetDisplay: String?,
        @ViewBuilder preview: @escaping (_ hovering: Bool) -> Preview
    ) {
        self.source = source
        self.title = title
        self.subtitle = subtitle
        self.badges = badges
        self.isFavorite = isFavorite
        self.targetDisplay = targetDisplay
        self.preview = preview
    }

    private var isActive: Bool { controller.isShowing(source, on: targetDisplay) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottom) {
                Color.black
                preview(hovering)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()

                // Top badges
                VStack {
                    HStack(spacing: 6) {
                        if isActive {
                            Badge(text: L10n.t("Now Playing"), systemImage: "checkmark.circle.fill", tint: .accentColor)
                        }
                        Spacer()
                        if isFavorite {
                            Image(systemName: "heart.fill")
                                .font(.caption)
                                .foregroundStyle(.pink)
                                .padding(5)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        ForEach(badges, id: \.self) { Badge(text: $0) }
                    }
                    Spacer()
                }
                .padding(8)

                // Hover action
                if hovering {
                    LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                    Button {
                        controller.apply(source, to: targetDisplay)
                    } label: {
                        Label(L10n.t("Set as Wallpaper"), systemImage: "photo.on.rectangle.angled")
                            .font(.callout.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.black)
                    .background(.white.opacity(0.92), in: Capsule())
                    .padding(.bottom, 12)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isActive ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isActive ? 2.5 : 1)
            )
            .shadow(color: .black.opacity(hovering ? 0.28 : 0.12), radius: hovering ? 14 : 6, y: hovering ? 8 : 3)
            .scaleEffect(hovering ? 1.015 : 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 2)
        }
        .contentShape(Rectangle())
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.18)) { hovering = inside }
        }
        .onTapGesture(count: 2) { controller.apply(source, to: targetDisplay) }
        .contextMenu { WallpaperActions(source: source, targetDisplay: targetDisplay) }
    }
}

/// The shared right-click menu for any wallpaper.
struct WallpaperActions: View {
    @EnvironmentObject private var controller: WallpaperController
    let source: WallpaperSource
    let targetDisplay: String?

    init(source: WallpaperSource, targetDisplay: String?) {
        self.source = source
        self.targetDisplay = targetDisplay
    }

    var body: some View {
        Button(L10n.t("Set as Wallpaper")) { controller.apply(source, to: targetDisplay) }
        if controller.displays.count > 1 {
            Button(L10n.t("Set on All Displays")) { controller.apply(source, to: nil) }
            Menu(L10n.t("Set on")) {
                ForEach(controller.displays) { display in
                    Button(display.name) { controller.apply(source, to: display.id) }
                }
            }
        }
        if case .video(let url) = source {
            Divider()
            let favorite = controller.video(for: url)?.isFavorite ?? false
            Button(favorite ? L10n.t("Unfavorite") : L10n.t("Favorite")) { controller.toggleFavorite(url) }
            Button(L10n.t("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Divider()
            Button(L10n.t("Remove from Library"), role: .destructive) { controller.remove(url) }
        }
    }
}

struct Badge: View {
    let text: String
    var systemImage: String?
    var tint: Color?

    var body: some View {
        HStack(spacing: 3) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background {
            if let tint {
                Capsule().fill(tint)
            } else {
                Capsule().fill(.black.opacity(0.45))
            }
        }
    }
}

/// Thumbnail + hover preview for a library video.
struct VideoCardPreview: View {
    @EnvironmentObject private var controller: WallpaperController
    let url: URL
    let hovering: Bool

    init(url: URL, hovering: Bool) {
        self.url = url
        self.hovering = hovering
    }

    var body: some View {
        ZStack {
            if let image = controller.thumbnails[url] {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "film").font(.title).foregroundStyle(.secondary)
            }
            if hovering {
                VideoLoopPreview(url: url).transition(.opacity)
            }
        }
    }
}

// MARK: - Control bar

/// Floating bar at the bottom of the main window.
struct ControlBar: View {
    @EnvironmentObject private var controller: WallpaperController
    @Binding var targetDisplay: String?

    init(targetDisplay: Binding<String?>) {
        _targetDisplay = targetDisplay
    }

    private var targetName: String {
        guard let targetDisplay else { return L10n.t("All Displays") }
        return controller.displays.first { $0.id == targetDisplay }?.name ?? L10n.t("All Displays")
    }

    private var currentName: String {
        if controller.musicActive, let track = controller.nowPlaying {
            return "♪ " + [track.title, track.artist].filter { !$0.isEmpty }.joined(separator: " — ")
        }
        if let targetDisplay {
            return controller.assignments[targetDisplay]?.displayName ?? L10n.t("Nothing set")
        }
        let names = Set(controller.assignments.values.map(\.displayName)).sorted()
        return names.isEmpty ? L10n.t("Nothing set") : names.joined(separator: ", ")
    }

    var body: some View {
        HStack(spacing: 14) {
            Menu {
                Button(L10n.t("All Displays")) { targetDisplay = nil }
                Divider()
                ForEach(controller.displays) { display in
                    Button(display.name) { targetDisplay = display.id }
                }
            } label: {
                Label(targetName, systemImage: controller.displays.count > 1 ? "display.2" : "display")
                    .font(.callout.weight(.medium))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Divider().frame(height: 18)

            VStack(alignment: .leading, spacing: 1) {
                Text(currentName).font(.callout.weight(.semibold)).lineLimit(1)
                Text(controller.statusText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }

            Spacer(minLength: 12)

            BarButton(systemImage: "shuffle", help: L10n.t("Shuffle")) { controller.shuffleNow() }
            BarButton(
                systemImage: controller.pausedByUser ? "play.fill" : "pause.fill",
                help: controller.pausedByUser ? L10n.t("Resume") : L10n.t("Pause"),
                prominent: true
            ) { controller.togglePause() }
            BarButton(systemImage: "xmark", help: L10n.t("Remove Wallpaper")) {
                controller.clear(displayID: targetDisplay)
            }
            .disabled(controller.assignments.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.18), radius: 18, y: 6)
    }
}

private struct BarButton: View {
    let systemImage: String
    let help: String
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 32, height: 32)
                .foregroundStyle(prominent ? Color.white : Color.primary)
                .background(
                    Circle().fill(prominent ? Color.accentColor : Color.primary.opacity(0.08))
                )
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Settings

struct SettingsForm: View {
    @EnvironmentObject private var controller: WallpaperController

    init() {}

    var body: some View {
        Form {
            Section(L10n.t("Power")) {
                Toggle(L10n.t("Pause on battery"), isOn: $controller.pauseOnBattery)
                Toggle(L10n.t("Pause in Low Power Mode"), isOn: $controller.pauseInLowPowerMode)
                Toggle(L10n.t("Pause when the Mac gets hot"), isOn: $controller.pauseWhenHot)
                Toggle(L10n.t("Pause when an app covers the screen"), isOn: $controller.pauseWhenCovered)
            }
            Section(L10n.t("Music Sync")) {
                Toggle(L10n.t("Sync with Apple Music and Spotify"), isOn: $controller.musicSyncEnabled)
                Text(L10n.t("While music plays, the wallpaper turns into a gradient made from the album artwork colors. macOS asks once for permission to read the artwork."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if controller.musicSyncEnabled {
                    LabeledContent(L10n.t("Now Playing")) {
                        if let track = controller.nowPlaying {
                            Text("\(track.title) — \(track.artist) (\(track.player.displayName))")
                                .lineLimit(1)
                        } else {
                            Text(L10n.t("Not playing")).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section(L10n.t("Animation")) {
                Toggle(L10n.t("React to the cursor"), isOn: $controller.reactsToCursor)
                Picker(L10n.t("Frame rate"), selection: $controller.framesPerSecond) {
                    Text("24 fps").tag(24)
                    Text("30 fps").tag(30)
                    Text("60 fps").tag(60)
                }
                Toggle(L10n.t("Full-resolution rendering (uses more power)"), isOn: $controller.highResolutionAnimations)
                Picker(L10n.t("Speed"), selection: $controller.playbackRate) {
                    Text("0.5×").tag(0.5)
                    Text("0.75×").tag(0.75)
                    Text("1×").tag(1.0)
                    Text("1.25×").tag(1.25)
                    Text("1.5×").tag(1.5)
                }
            }
            Section(L10n.t("Videos")) {
                Toggle(L10n.t("Mute videos"), isOn: $controller.muted)
                Toggle(L10n.t("Fill screen (crop to fit)"), isOn: $controller.fillScreen)
            }
            Section(L10n.t("Shuffle")) {
                Toggle(L10n.t("Change wallpaper automatically"), isOn: $controller.shuffleEnabled)
                Stepper(
                    L10n.f("Every %d min", controller.shuffleMinutes),
                    value: $controller.shuffleMinutes,
                    in: 5...240,
                    step: 5
                )
                .disabled(!controller.shuffleEnabled)
                Toggle(L10n.t("Only favorites"), isOn: $controller.shuffleOnlyFavorites)
                Toggle(L10n.t("Include animated wallpapers"), isOn: $controller.shuffleIncludesAnimated)
            }
            Section(L10n.t("Lock Screen")) {
                Toggle(L10n.t("Use the current wallpaper as the desktop picture"), isOn: $controller.syncDesktopPicture)
                Text(L10n.t("macOS shows the desktop picture behind the login window, so the lock screen matches your wallpaper."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section(L10n.t("General")) {
                Toggle(L10n.t("Launch at login"), isOn: Binding(
                    get: { controller.launchesAtLogin },
                    set: { controller.setLaunchAtLogin($0) }
                ))
                if let error = controller.launchAtLoginError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
    }
}
