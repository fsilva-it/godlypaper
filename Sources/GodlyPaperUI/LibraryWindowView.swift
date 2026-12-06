import AppKit
import GPCore
import LibraryKit
import SwiftUI
import UniformTypeIdentifiers
import WallpaperEngine

/// The main window: Library / Displays / Gallery / Settings. In-window
/// settings (not a `Settings` scene) — fewer accessory-app activation quirks.
public struct LibraryWindowView: View {
    public enum Section: String, CaseIterable, Identifiable {
        case library = "Library"
        case displays = "Displays"
        case gallery = "Gallery"
        case settings = "Settings"

        public var id: String { rawValue }

        var icon: String {
            switch self {
            case .library: "photo.on.rectangle.angled"
            case .displays: "display.2"
            case .gallery: "sparkles.rectangle.stack"
            case .settings: "gearshape"
            }
        }
    }

    @State private var section: Section = .library

    public init() {}

    public var body: some View {
        NavigationSplitView {
            List(Section.allCases, selection: $section) { section in
                Label(section.rawValue, systemImage: section.icon).tag(section)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180)
        } detail: {
            switch section {
            case .library: LibraryGridView()
            case .displays: DisplaysSettingsView()
            case .gallery: GalleryView()
            case .settings: AppSettingsView()
            }
        }
        .frame(minWidth: 760, minHeight: 480)
    }
}

// MARK: - Library grid

struct LibraryGridView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(WallpaperCoordinator.self) private var coordinator
    @Environment(ImportPipelineBox.self) private var pipeline

    @State private var importError: String?
    @State private var inspecting: WallpaperItem?
    @State private var isDropTargeted = false

    private let columns = [GridItem(.adaptive(minimum: 220, maximum: 300), spacing: 16)]

    var body: some View {
        Group {
            if library.items.isEmpty {
                ContentUnavailableView(
                    "No wallpapers yet",
                    systemImage: "photo.on.rectangle.angled",
                    description: Text("Import a video, a web wallpaper folder, or drop files here.")
                )
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(library.items) { item in
                            WallpaperCell(item: item)
                                .contextMenu { cellMenu(item) }
                                .onTapGesture(count: 2) {
                                    Task { await coordinator.apply(item, to: .allDisplays) }
                                }
                        }
                    }
                    .padding(16)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Import…", systemImage: "plus") { pickAndImport() }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(.tint, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .padding(8)
            }
        }
        .alert("Import failed", isPresented: .init(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
        .sheet(item: $inspecting) { item in
            PropertyInspectorView(item: item)
        }
        .navigationTitle("Library")
    }

    @ViewBuilder
    private func cellMenu(_ item: WallpaperItem) -> some View {
        Button("Apply to All Displays") {
            Task { await coordinator.apply(item, to: .allDisplays) }
        }
        Menu("Apply to Display") {
            ForEach(NSScreen.screens, id: \.self) { screen in
                if let key = screen.stableKey {
                    Button(screen.localizedName) {
                        Task { await coordinator.apply(item, to: .display(key)) }
                    }
                }
            }
        }
        if !(item.manifest.properties ?? [:]).isEmpty {
            Button("Edit Properties…") { inspecting = item }
        }
        Divider()
        Button("Reveal in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([library.folderURL(for: item)])
        }
        Button("Delete", role: .destructive) {
            Task { await coordinator.delete(item) }
        }
    }

    private func pickAndImport() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [
            .movie, .mpeg4Movie, .quickTimeMovie, .html, .folder,
            UTType(filenameExtension: "godlypaper") ?? .zip, .zip,
        ]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        importURLs(panel.urls)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in importURLs([url]) }
            }
        }
        return !providers.isEmpty
    }

    private func importURLs(_ urls: [URL]) {
        Task {
            for url in urls {
                do {
                    _ = try await pipeline.pipeline.importURL(url)
                } catch {
                    importError = friendlyImportError(error, url: url)
                }
            }
        }
    }
}

func friendlyImportError(_ error: Error, url: URL) -> String {
    switch error as? ImportError {
    case .webMNotSupported:
        "\(url.lastPathComponent): WebM/MKV isn't supported by macOS video decoding. Convert to MP4 (HEVC) first."
    case .sceneNotSupported:
        "\(url.lastPathComponent): Wallpaper Engine *scene* wallpapers aren't supported yet — web and video wallpapers are."
    case .videoNotPlayable(let name):
        "\(name) can't be played by macOS."
    case .entryMissing(let entry):
        "The package is missing its entry file (\(entry))."
    case .manifestInvalid(let detail):
        "Invalid manifest: \(detail)"
    case .archiveUnsafe:
        "The archive contains unsafe paths and was rejected."
    case .unsupportedFile(let name):
        "\(name) isn't a supported wallpaper format."
    case .none:
        String(describing: error)
    }
}

/// `ImportPipeline` is a struct; boxed for SwiftUI environment injection.
@MainActor
@Observable
public final class ImportPipelineBox {
    public let pipeline: ImportPipeline
    public init(_ pipeline: ImportPipeline) {
        self.pipeline = pipeline
    }
}

struct WallpaperCell: View {
    @Environment(LibraryStore.self) private var library
    let item: WallpaperItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(.quaternary)
                if let url = library.thumbnailURL(for: item),
                   let image = NSImage(contentsOf: url) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: item.type == .video ? "film" : "globe")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 130)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            HStack {
                Text(item.title).font(.callout).lineLimit(1)
                Spacer()
                Text(item.type == .video ? "VIDEO" : "WEB")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

extension NSScreen {
    /// Stable key matching the engine's `DisplayKey`.
    var stableKey: String? {
        guard let id = displayID else { return nil }
        return DisplayKey(forDisplayID: id).rawValue
    }
}
