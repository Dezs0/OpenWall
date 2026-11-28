import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Opens and owns the main app window. While it is open the app shows in the Dock.
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    static let shared = MainWindowController()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let root = MainView().environmentObject(WallpaperController.shared)
            let hosting = NSHostingController(rootView: root)
            hosting.sizingOptions = [.minSize]
            let window = NSWindow(contentViewController: hosting)
            window.title = "OpenWall"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 1180, height: 760))
            window.center()
            window.setFrameAutosaveName("OpenWallMainWindow")
            window.delegate = self
            self.window = window
        }
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        // Back to a menu bar only app.
        NSApp.setActivationPolicy(.accessory)
    }
}

enum SidebarItem: Hashable {
    case allVideos, favorites, animated, folder(URL), displays, settings
}

struct MainView: View {
    @EnvironmentObject private var controller: WallpaperController
    @State private var selection: SidebarItem? = .allVideos
    @State private var targetDisplay: String?
    @State private var search = ""
    @State private var dropTargeted = false

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } detail: {
            ZStack(alignment: .bottom) {
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if showsControlBar {
                    ControlBar(targetDisplay: $targetDisplay)
                        .frame(maxWidth: 720)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 18)
                }
            }
            .overlay { if dropTargeted { DropOverlay() } }
            .dropDestination(for: URL.self) { urls, _ in
                controller.importVideos(urls) > 0
            } isTargeted: { targeted in
                withAnimation(.easeOut(duration: 0.15)) { dropTargeted = targeted }
            }
        }
        .frame(minWidth: 900, minHeight: 600)
        .onChange(of: selection) { search = "" }
    }

    private var showsControlBar: Bool {
        selection != .settings
    }

    // MARK: Sidebar

    private var sidebar: some View {
        List(selection: $selection) {
            Section(L10n.t("Library")) {
                NavigationLink(value: SidebarItem.allVideos) {
                    SidebarRow(title: L10n.t("All Videos"), systemImage: "film.stack", count: controller.videos.count)
                }
                NavigationLink(value: SidebarItem.favorites) {
                    SidebarRow(
                        title: L10n.t("Favorites"),
                        systemImage: "heart",
                        count: controller.videos.filter(\.isFavorite).count
                    )
                }
                NavigationLink(value: SidebarItem.animated) {
                    SidebarRow(title: L10n.t("Animated"), systemImage: "sparkles", count: AnimatedWallpaper.all.count)
                }
            }
            Section(L10n.t("Folders")) {
                ForEach(controller.watchedFolders, id: \.self) { folder in
                    NavigationLink(value: SidebarItem.folder(folder)) {
                        SidebarRow(
                            title: folder.lastPathComponent,
                            systemImage: "folder",
                            count: controller.videos.filter { $0.fromFolder == folder }.count
                        )
                    }
                    .contextMenu {
                        Button(L10n.t("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
                        Button(L10n.t("Stop Watching"), role: .destructive) {
                            if selection == .folder(folder) { selection = .allVideos }
                            controller.removeWatchedFolder(folder)
                        }
                    }
                }
                Button {
                    controller.showAddFolderPanel()
                } label: {
                    Label(L10n.t("Add Folder…"), systemImage: "plus")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            Section(L10n.t("Your Mac")) {
                NavigationLink(value: SidebarItem.displays) {
                    SidebarRow(title: L10n.t("Displays"), systemImage: "display.2", count: controller.displays.count)
                }
                NavigationLink(value: SidebarItem.settings) {
                    SidebarRow(title: L10n.t("Settings"), systemImage: "gearshape", count: nil)
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top) {
            HStack(spacing: 8) {
                Image(systemName: "play.rectangle.on.rectangle.fill")
                    .font(.title3)
                    .foregroundStyle(.tint)
                Text("OpenWall").font(.title3.weight(.bold))
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.top, 34)
            .padding(.bottom, 6)
        }
    }

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        switch selection ?? .allVideos {
        case .allVideos:
            VideoGallery(
                title: L10n.t("All Videos"),
                items: controller.videos,
                search: $search,
                targetDisplay: targetDisplay,
                emptyTitle: L10n.t("Drop videos here"),
                emptyDetail: L10n.t("Drag .mp4 or .mov files or whole folders into this window, or use Import.")
            )
        case .favorites:
            VideoGallery(
                title: L10n.t("Favorites"),
                items: controller.videos.filter(\.isFavorite),
                search: $search,
                targetDisplay: targetDisplay,
                emptyTitle: L10n.t("No favorites yet"),
                emptyDetail: L10n.t("Right-click a wallpaper and choose Favorite.")
            )
        case .folder(let folder):
            VideoGallery(
                title: folder.lastPathComponent,
                items: controller.videos.filter { $0.fromFolder == folder },
                search: $search,
                targetDisplay: targetDisplay,
                emptyTitle: L10n.t("Drop videos here"),
                emptyDetail: folder.path
            )
        case .animated:
            AnimatedGallery(search: $search, targetDisplay: targetDisplay)
        case .displays:
            DisplaysPage()
        case .settings:
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    PageTitle(title: L10n.t("Settings"), subtitle: nil)
                    SettingsForm()
                        .scrollDisabled(true)
                        .frame(maxWidth: 640, alignment: .leading)
                }
                .padding(.horizontal, 28)
                .padding(.top, 30)
                .padding(.bottom, 30)
            }
        }
    }
}

// MARK: - Pages

private let galleryColumns = [GridItem(.adaptive(minimum: 250, maximum: 420), spacing: 22)]

private struct VideoGallery: View {
    @EnvironmentObject private var controller: WallpaperController
    let title: String
    let items: [VideoItem]
    @Binding var search: String
    let targetDisplay: String?
    let emptyTitle: String
    let emptyDetail: String

    private var visible: [VideoItem] {
        let filtered = search.isEmpty
            ? items
            : items.filter { $0.name.localizedCaseInsensitiveContains(search) }
        return controller.librarySort.sorted(filtered)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                GalleryHeader(
                    title: title,
                    subtitle: L10n.f("%d videos", items.count),
                    search: $search,
                    showsSort: true
                )
                if items.isEmpty {
                    EmptyState(systemImage: "square.and.arrow.down.on.square", title: emptyTitle, detail: emptyDetail)
                } else if visible.isEmpty {
                    EmptyState(systemImage: "magnifyingglass", title: L10n.t("No results"), detail: search)
                } else {
                    LazyVGrid(columns: galleryColumns, spacing: 24) {
                        ForEach(visible) { item in
                            WallpaperCard(
                                source: .video(item.url),
                                title: item.name,
                                subtitle: subtitle(for: item),
                                badges: item.metadata.map { [$0.resolutionLabel] } ?? [],
                                isFavorite: item.isFavorite,
                                targetDisplay: targetDisplay
                            ) { hovering in
                                VideoCardPreview(url: item.url, hovering: hovering)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 30)
            .padding(.bottom, 110)
        }
    }

    private func subtitle(for item: VideoItem) -> String? {
        guard let m = item.metadata else { return nil }
        return [m.durationLabel, m.frameRateLabel, m.sizeLabel].compactMap { $0 }.joined(separator: " · ")
    }
}

private struct AnimatedGallery: View {
    @Binding var search: String
    let targetDisplay: String?

    private var visible: [AnimatedWallpaper] {
        search.isEmpty
            ? AnimatedWallpaper.all
            : AnimatedWallpaper.all.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                GalleryHeader(
                    title: L10n.t("Animated"),
                    subtitle: L10n.t("Generated in real time on the GPU. No downloads needed."),
                    search: $search,
                    showsSort: false
                )
                if visible.isEmpty {
                    EmptyState(systemImage: "magnifyingglass", title: L10n.t("No results"), detail: search)
                } else {
                    LazyVGrid(columns: galleryColumns, spacing: 24) {
                        ForEach(visible) { wallpaper in
                            WallpaperCard(
                                source: .animated(wallpaper.id),
                                title: wallpaper.name,
                                subtitle: "Metal",
                                targetDisplay: targetDisplay
                            ) { hovering in
                                AnimatedPreview(wallpaper: wallpaper, playing: hovering)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 30)
            .padding(.bottom, 110)
        }
    }
}

private struct DisplaysPage: View {
    @EnvironmentObject private var controller: WallpaperController

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageTitle(title: L10n.t("Displays"), subtitle: nil)
                ForEach(controller.displays) { display in
                    DisplayRow(display: display)
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 30)
            .padding(.bottom, 110)
        }
    }
}

private struct DisplayRow: View {
    @EnvironmentObject private var controller: WallpaperController
    let display: Display

    var body: some View {
        let source = controller.assignments[display.id]
        HStack(spacing: 20) {
            ZStack {
                Color.black
                switch source {
                case .animated(let id):
                    if let wallpaper = AnimatedWallpaper.named(id) {
                        AnimatedPreview(wallpaper: wallpaper, playing: false)
                    }
                case .video(let url):
                    VideoCardPreview(url: url, hovering: false)
                case nil:
                    Image(systemName: "display").font(.largeTitle).foregroundStyle(.secondary)
                }
            }
            .frame(width: 280, height: 158)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))

            VStack(alignment: .leading, spacing: 6) {
                Text(display.name).font(.title3.weight(.semibold))
                Text(display.resolutionLabel).font(.callout).foregroundStyle(.secondary)
                Text(source?.displayName ?? L10n.t("Nothing set")).font(.callout)
                HStack {
                    Menu(L10n.t("Change…")) {
                        Section(L10n.t("Animated")) {
                            ForEach(AnimatedWallpaper.all) { wallpaper in
                                Button(wallpaper.name) { controller.apply(.animated(wallpaper.id), to: display.id) }
                            }
                        }
                        Section(L10n.t("Videos")) {
                            ForEach(controller.videos) { item in
                                Button(item.name) { controller.apply(.video(item.url), to: display.id) }
                            }
                        }
                    }
                    .fixedSize()
                    if source != nil {
                        Button(L10n.t("Remove Wallpaper")) { controller.clear(displayID: display.id) }
                    }
                }
                .padding(.top, 4)
            }
            Spacer()
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.primary.opacity(0.04)))
    }
}

// MARK: - Page pieces

private struct PageTitle: View {
    let title: String
    let subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 30, weight: .bold))
            if let subtitle {
                Text(subtitle).font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

private struct GalleryHeader: View {
    @EnvironmentObject private var controller: WallpaperController
    let title: String
    let subtitle: String
    @Binding var search: String
    let showsSort: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            PageTitle(title: title, subtitle: subtitle)
            Spacer()
            SearchField(text: $search)
                .frame(width: 220)
            if showsSort {
                Menu {
                    Picker(L10n.t("Sort"), selection: $controller.librarySort) {
                        ForEach(LibrarySort.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(L10n.t("Sort"))
            }
            Button {
                controller.showImportPanel()
            } label: {
                Label(L10n.t("Import…"), systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }
}

private struct SearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L10n.t("Search"), text: $text)
                .textFieldStyle(.plain)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.06)))
    }
}

private struct SidebarRow: View {
    let title: String
    let systemImage: String
    let count: Int?

    var body: some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer()
            if let count, count > 0 {
                Text("\(count)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }
}

private struct EmptyState: View {
    let systemImage: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.secondary)
            Text(title).font(.title3.weight(.semibold))
            Text(detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 90)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [7, 6]))
                .foregroundStyle(Color.primary.opacity(0.15))
        )
    }
}

private struct DropOverlay: View {
    var body: some View {
        ZStack {
            Color.accentColor.opacity(0.10)
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [10, 8]))
                .padding(16)
            VStack(spacing: 10) {
                Image(systemName: "square.and.arrow.down").font(.system(size: 46, weight: .light))
                Text(L10n.t("Drop videos here")).font(.title2.weight(.semibold))
            }
            .foregroundStyle(Color.accentColor)
        }
        .allowsHitTesting(false)
    }
}
