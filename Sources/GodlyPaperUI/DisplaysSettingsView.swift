import AppKit
import GPCore
import LibraryKit
import SwiftUI
import WallpaperEngine

/// Miniature arrangement canvas mirroring `NSScreen.screens` geometry (like
/// System Settings → Displays); click a display to pick its wallpaper.
struct DisplaysSettingsView: View {
    @Environment(WallpaperCoordinator.self) private var coordinator
    @Environment(LibraryStore.self) private var library

    @State private var selectedDisplayKey: String?
    @State private var screensToken = 0 // bumped on screen changes to re-read NSScreen

    var body: some View {
        VStack(spacing: 20) {
            arrangementCanvas
                .frame(maxHeight: 260)
                .padding(.top, 20)

            if let key = selectedDisplayKey,
               let screen = NSScreen.screens.first(where: { $0.stableKey == key }) {
                displayDetail(screen: screen, key: key)
            } else {
                Text("Click a display to choose its wallpaper.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding()
        .navigationTitle("Displays")
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didChangeScreenParametersNotification
        )) { _ in screensToken += 1 }
    }

    private var arrangementCanvas: some View {
        GeometryReader { proxy in
            let screens = NSScreen.screens
            let union = screens.reduce(CGRect.null) { $0.union($1.frame) }
            let scale = min(
                proxy.size.width / max(union.width, 1),
                proxy.size.height / max(union.height, 1)
            ) * 0.9
            let offset = CGPoint(
                x: (proxy.size.width - union.width * scale) / 2,
                y: (proxy.size.height - union.height * scale) / 2
            )
            ZStack(alignment: .topLeading) {
                ForEach(screens, id: \.self) { screen in
                    let frame = screen.frame
                    let key = screen.stableKey
                    let item = key.flatMap { coordinator.assignedItem(forDisplayKey: $0) }
                    DisplayTile(
                        name: screen.localizedName,
                        title: item?.title,
                        thumbnail: item.flatMap { library.thumbnailURL(for: $0) },
                        isSelected: key != nil && key == selectedDisplayKey
                    )
                    .frame(width: frame.width * scale, height: frame.height * scale)
                    .offset(
                        x: offset.x + (frame.minX - union.minX) * scale,
                        // Cocoa Y grows up; the canvas Y grows down.
                        y: offset.y + (union.maxY - frame.maxY) * scale
                    )
                    .onTapGesture { selectedDisplayKey = key }
                }
            }
            .id(screensToken)
        }
    }

    @ViewBuilder
    private func displayDetail(screen: NSScreen, key: String) -> some View {
        let assigned = coordinator.assignedItem(forDisplayKey: key)
        VStack(spacing: 12) {
            Text(screen.localizedName).font(.headline)
            HStack {
                Menu(assigned?.title ?? "No wallpaper") {
                    ForEach(library.items) { item in
                        Button(item.title) {
                            Task { await coordinator.apply(item, to: .display(key)) }
                        }
                    }
                    if assigned != nil {
                        Divider()
                        Button("Remove Wallpaper", role: .destructive) {
                            Task { await coordinator.clearDisplay(key) }
                        }
                    }
                }
                .frame(maxWidth: 320)

                if assigned?.type == .video {
                    Picker("Fit", selection: fitBinding(key: key)) {
                        Text("Fill").tag(FitMode.fill)
                        Text("Fit").tag(FitMode.fit)
                        Text("Stretch").tag(FitMode.stretch)
                        Text("Center").tag(FitMode.center)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 280)
                }
            }
        }
    }

    private func fitBinding(key: String) -> Binding<FitMode> {
        Binding(
            get: {
                coordinator.assignedItem(forDisplayKey: key)?.manifest.fit ?? .fill
            },
            set: { fit in
                Task { await coordinator.setFitMode(fit, forDisplayKey: key) }
            }
        )
    }
}

private struct DisplayTile: View {
    let name: String
    let title: String?
    let thumbnail: URL?
    let isSelected: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6).fill(.quaternary)
            if let thumbnail, let image = NSImage(contentsOf: thumbnail) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            VStack {
                Spacer()
                Text(title ?? name)
                    .font(.caption)
                    .lineLimit(1)
                    .padding(4)
                    .frame(maxWidth: .infinity)
                    .background(.black.opacity(0.45))
                    .foregroundStyle(.white)
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(isSelected ? Color.accentColor : .secondary.opacity(0.4),
                              lineWidth: isSelected ? 3 : 1)
        }
    }
}
