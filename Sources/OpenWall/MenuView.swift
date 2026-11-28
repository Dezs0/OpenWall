import AppKit
import SwiftUI

struct MenuView: View {
    @EnvironmentObject private var controller: WallpaperController
    @State private var tab: Tab = .library
    /// nil means "all displays".
    @State private var targetDisplay: String?

    enum Tab: String, CaseIterable, Identifiable {
        case library = "Library"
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

            switch tab {
            case .library: LibraryView(targetDisplay: $targetDisplay)
            case .settings: SettingsView()
            }

            Divider()
            footer
        }
        .padding(14)
        .frame(width: 380)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("OpenWall").font(.headline)
                Text(controller.statusText).font(.caption).foregroundStyle(.secondary)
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
            .disabled(controller.library.isEmpty)
        }
    }

    private var footer: some View {
        HStack {
            Button("Add Videos…") { controller.addVideos() }
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}

private struct LibraryView: View {
    @EnvironmentObject private var controller: WallpaperController
    @Binding var targetDisplay: String?

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if controller.displays.count > 1 {
                Picker("Apply to", selection: $targetDisplay) {
                    Text("All displays").tag(String?.none)
                    ForEach(controller.displays) { display in
                        Text(display.name).tag(String?.some(display.id))
                    }
                }
            }

            if controller.library.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "film.stack").font(.largeTitle).foregroundStyle(.secondary)
                    Text("Add your own videos (.mp4, .mov) to get started.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 140)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(controller.library, id: \.self) { url in
                            Thumbnail(url: url, isActive: isActive(url))
                                .onTapGesture { controller.apply(url, to: targetDisplay) }
                                .contextMenu {
                                    Button("Set on all displays") { controller.apply(url, to: nil) }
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
                .frame(height: 240)
            }

            if !controller.assignments.isEmpty {
                Button("Remove wallpaper") { controller.clear(displayID: targetDisplay) }
                    .buttonStyle(.link)
            }
        }
    }

    private func isActive(_ url: URL) -> Bool {
        if let targetDisplay { return controller.assignments[targetDisplay] == url }
        return controller.assignments.values.contains(url)
    }
}

private struct Thumbnail: View {
    @EnvironmentObject private var controller: WallpaperController
    let url: URL
    let isActive: Bool

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Rectangle().fill(Color.black.opacity(0.6))
                if let image = controller.thumbnails[url] {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "film").foregroundStyle(.secondary)
                }
            }
            .frame(height: 60)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(isActive ? Color.accentColor : Color.clear, lineWidth: 2)
            )
            Text(url.deletingPathExtension().lastPathComponent)
                .font(.caption2)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .contentShape(Rectangle())
        .help(url.path)
    }
}

private struct SettingsView: View {
    @EnvironmentObject private var controller: WallpaperController

    var body: some View {
        Form {
            Section("Power") {
                Toggle("Pause on battery", isOn: $controller.pauseOnBattery)
                Toggle("Pause when an app covers the screen", isOn: $controller.pauseWhenCovered)
            }
            Section("Playback") {
                Toggle("Mute videos", isOn: $controller.muted)
                Toggle("Fill screen (crop to fit)", isOn: $controller.fillScreen)
                Picker("Speed", selection: $controller.playbackRate) {
                    Text("0.5×").tag(0.5)
                    Text("0.75×").tag(0.75)
                    Text("1×").tag(1.0)
                    Text("1.25×").tag(1.25)
                }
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
        .frame(height: 320)
    }
}
