import AppKit
import SwiftUI

/// The compact menu bar window: status, quick controls and a quick-pick grid.
struct MenuView: View {
    @EnvironmentObject private var controller: WallpaperController

    private let columns = [GridItem(.adaptive(minimum: 96), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if !controller.videos.isEmpty {
                        SectionLabel(text: L10n.t("Videos"))
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(Array(LibrarySort.dateAdded.sorted(controller.videos).prefix(9))) { item in
                                QuickTile(source: .video(item.url), title: item.name) { hovering in
                                    VideoCardPreview(url: item.url, hovering: hovering)
                                }
                            }
                        }
                    }
                    SectionLabel(text: L10n.t("Animated"))
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(AnimatedWallpaper.all) { wallpaper in
                            QuickTile(source: .animated(wallpaper.id), title: wallpaper.name) { hovering in
                                AnimatedPreview(wallpaper: wallpaper, playing: hovering)
                            }
                        }
                    }
                }
            }
            .frame(height: 300)

            Divider()
            footer
        }
        .padding(14)
        .frame(width: 340)
    }

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("OpenWall").font(.headline)
                Text(controller.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button {
                controller.shuffleNow()
            } label: {
                Image(systemName: "shuffle")
            }
            .help(L10n.t("Shuffle"))
            Button {
                controller.togglePause()
            } label: {
                Image(systemName: controller.pausedByUser ? "play.fill" : "pause.fill")
            }
            .help(controller.pausedByUser ? L10n.t("Resume") : L10n.t("Pause"))
        }
    }

    private var footer: some View {
        HStack {
            Button(L10n.t("Open OpenWall")) { MainWindowController.shared.show() }
                .keyboardShortcut("o")
            Button(L10n.t("Import…")) { controller.showImportPanel() }
            Spacer()
            Button(L10n.t("Quit OpenWall")) { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}

private struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
    }
}

private struct QuickTile<Preview: View>: View {
    @EnvironmentObject private var controller: WallpaperController
    let source: WallpaperSource
    let title: String
    let preview: (Bool) -> Preview
    @State private var hovering = false

    init(source: WallpaperSource, title: String, @ViewBuilder preview: @escaping (Bool) -> Preview) {
        self.source = source
        self.title = title
        self.preview = preview
    }

    var body: some View {
        let active = controller.isShowing(source, on: nil)
        VStack(spacing: 3) {
            ZStack {
                Color.black
                preview(hovering)
            }
            .frame(height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(active ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: active ? 2 : 1)
            )
            Text(title).font(.caption2).lineLimit(1).truncationMode(.middle)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { controller.apply(source, to: nil) }
        .contextMenu { WallpaperActions(source: source, targetDisplay: nil) }
    }
}
