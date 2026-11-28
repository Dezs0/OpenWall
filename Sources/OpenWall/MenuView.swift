import AppKit
import SwiftUI

struct MenuView: View {
    @EnvironmentObject private var controller: WallpaperController
    @State private var tab: Tab = .wallpapers
    /// nil means "all displays".
    @State private var targetDisplay: String?

    enum Tab: String, CaseIterable, Identifiable {
        case wallpapers = "Wallpapers"
        case explore = "Explore"
        case settings = "Settings"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Picker("", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if tab != .settings, controller.displays.count > 1 {
                Picker("Apply to", selection: $targetDisplay) {
                    Text("All displays").tag(String?.none)
                    ForEach(controller.displays) { display in
                        Text(display.name).tag(String?.some(display.id))
                    }
                }
            }

            switch tab {
            case .wallpapers: WallpapersView(targetDisplay: targetDisplay)
            case .explore: ExploreView(targetDisplay: targetDisplay)
            case .settings: SettingsView()
            }

            Divider()
            footer
        }
        .padding(14)
        .frame(width: 420)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("OpenWall").font(.headline)
                Text(controller.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button {
                controller.togglePause()
            } label: {
                Image(systemName: controller.pausedByUser ? "play.fill" : "pause.fill")
            }
            .help(controller.pausedByUser ? "Resume" : "Pause")
            Button {
                controller.shuffleNow()
            } label: {
                Image(systemName: "shuffle")
            }
            .help("Shuffle now")
        }
    }

    private var footer: some View {
        HStack {
            Button("Add Videos…") { controller.addVideos() }
            if !controller.assignments.isEmpty {
                Button("Remove Wallpaper") { controller.clear(displayID: targetDisplay) }
            }
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}

// MARK: - Wallpapers tab

private struct WallpapersView: View {
    @EnvironmentObject private var controller: WallpaperController
    let targetDisplay: String?

    private let columns = [GridItem(.adaptive(minimum: 120), spacing: 10)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle("Animated")
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(AnimatedWallpaper.all) { wallpaper in
                        let source = WallpaperSource.animated(wallpaper.id)
                        Tile(title: wallpaper.name, isActive: controller.isShowing(source, on: targetDisplay)) {
                            AnimatedPreview(wallpaper: wallpaper)
                        }
                        .onTapGesture { controller.apply(source, to: targetDisplay) }
                        .contextMenu {
                            Button("Set on all displays") { controller.apply(source, to: nil) }
                        }
                    }
                }

                SectionTitle("My Videos")
                if controller.library.isEmpty {
                    Text("Add your own .mp4 or .mov files with “Add Videos…”, or download some from Explore.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(controller.library, id: \.self) { url in
                            let source = WallpaperSource.video(url)
                            Tile(title: source.displayName, isActive: controller.isShowing(source, on: targetDisplay)) {
                                if let image = controller.thumbnails[url] {
                                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                                } else {
                                    Image(systemName: "film").foregroundStyle(.secondary)
                                }
                            }
                            .help(url.path)
                            .onTapGesture { controller.apply(source, to: targetDisplay) }
                            .contextMenu {
                                Button("Set on all displays") { controller.apply(source, to: nil) }
                                Button("Show in Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([url])
                                }
                                Divider()
                                Button("Remove from library", role: .destructive) {
                                    controller.remove(url)
                                }
                            }
                        }
                    }
                }
            }
        }
        .frame(height: 380)
    }
}

// MARK: - Explore tab

private struct ExploreView: View {
    @EnvironmentObject private var controller: WallpaperController
    let targetDisplay: String?

    private let columns = [GridItem(.adaptive(minimum: 120), spacing: 10)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch controller.catalogState {
            case .idle, .loading:
                ProgressView("Loading catalog…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                notice(
                    "Couldn't load the catalog",
                    detail: message,
                    action: ("Try Again", { controller.loadCatalog(force: true) })
                )
            case .loaded where controller.catalogItems.isEmpty:
                notice(
                    "The community catalog is empty for now",
                    detail: "Anyone can add freely licensed wallpapers to it with a pull request.",
                    action: ("How to contribute", {
                        NSWorkspace.shared.open(URL(string: "https://github.com/Dezs0/OpenWall/tree/main/Catalog")!)
                    })
                )
            case .loaded:
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(controller.catalogItems) { item in
                            CatalogTile(item: item, targetDisplay: targetDisplay)
                        }
                    }
                }
            }
            if let error = controller.downloadError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        }
        .frame(height: 380)
        .onAppear { controller.loadCatalog() }
    }

    private func notice(_ title: String, detail: String, action: (String, () -> Void)) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "sparkles.tv").font(.largeTitle).foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(action.0, action: action.1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct CatalogTile: View {
    @EnvironmentObject private var controller: WallpaperController
    let item: CatalogItem
    let targetDisplay: String?

    var body: some View {
        let isActive = controller.isDownloaded(item)
            && controller.isShowing(.video(CatalogClient.localFile(for: item)), on: targetDisplay)
        Tile(title: item.title, subtitle: item.author, isActive: isActive) {
            ZStack {
                if let preview = item.preview {
                    AsyncImage(url: preview) { image in
                        image.resizable().aspectRatio(contentMode: .fill)
                    } placeholder: {
                        Image(systemName: "photo").foregroundStyle(.secondary)
                    }
                } else {
                    Image(systemName: "film").foregroundStyle(.secondary)
                }
                if controller.downloading.contains(item.id) {
                    Color.black.opacity(0.45)
                    ProgressView().controlSize(.small)
                } else if !controller.isDownloaded(item) {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .padding(4)
                }
            }
        }
        .help("\(item.title) by \(item.author) · \(item.license)")
        .onTapGesture { controller.applyCatalogItem(item, to: targetDisplay) }
        .contextMenu {
            Button("Set on all displays") { controller.applyCatalogItem(item, to: nil) }
            if let source = item.source {
                Button("Open source page") { NSWorkspace.shared.open(source) }
            }
        }
    }
}

// MARK: - Settings tab

private struct SettingsView: View {
    @EnvironmentObject private var controller: WallpaperController

    var body: some View {
        Form {
            Section("Power") {
                Toggle("Pause on battery", isOn: $controller.pauseOnBattery)
                Toggle("Pause when an app covers the screen", isOn: $controller.pauseWhenCovered)
            }
            Section("Animation") {
                Picker("Frame rate", selection: $controller.framesPerSecond) {
                    Text("24 fps").tag(24)
                    Text("30 fps").tag(30)
                    Text("60 fps").tag(60)
                }
                Toggle("Full-resolution rendering (uses more power)", isOn: $controller.highResolutionAnimations)
                Picker("Speed", selection: $controller.playbackRate) {
                    Text("0.5×").tag(0.5)
                    Text("0.75×").tag(0.75)
                    Text("1×").tag(1.0)
                    Text("1.25×").tag(1.25)
                    Text("1.5×").tag(1.5)
                }
            }
            Section("Videos") {
                Toggle("Mute videos", isOn: $controller.muted)
                Toggle("Fill screen (crop to fit)", isOn: $controller.fillScreen)
            }
            Section("Shuffle") {
                Toggle("Change wallpaper automatically", isOn: $controller.shuffleEnabled)
                Stepper(
                    "Every \(controller.shuffleMinutes) min",
                    value: $controller.shuffleMinutes,
                    in: 5...240,
                    step: 5
                )
                .disabled(!controller.shuffleEnabled)
                Toggle("Include animated wallpapers", isOn: $controller.shuffleIncludesAnimated)
            }
            Section("General") {
                Toggle("Launch at login", isOn: Binding(
                    get: { controller.launchesAtLogin },
                    set: { controller.setLaunchAtLogin($0) }
                ))
                if let error = controller.launchAtLoginError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .frame(height: 420)
    }
}

// MARK: - Shared pieces

private struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
    }
}

private struct Tile<Content: View>: View {
    let title: String
    var subtitle: String?
    let isActive: Bool
    @ViewBuilder let content: () -> Content

    init(title: String, subtitle: String? = nil, isActive: Bool, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.isActive = isActive
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ZStack {
                Rectangle().fill(Color.black.opacity(0.6))
                content()
            }
            .frame(height: 68)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isActive ? Color.accentColor : Color.white.opacity(0.08), lineWidth: isActive ? 2.5 : 1)
            )
            Text(title).font(.caption).lineLimit(1).truncationMode(.middle)
            if let subtitle {
                Text(subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .contentShape(Rectangle())
    }
}

/// A small live preview of an animated wallpaper.
private struct AnimatedPreview: NSViewRepresentable {
    let wallpaper: AnimatedWallpaper

    func makeNSView(context: Context) -> NSView {
        guard let view = ShaderView(wallpaper: wallpaper, framesPerSecond: 24) else {
            return NSView()
        }
        view.highResolution = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    static func dismantleNSView(_ nsView: NSView, coordinator: ()) {
        (nsView as? ShaderView)?.setPlaying(false)
    }
}
