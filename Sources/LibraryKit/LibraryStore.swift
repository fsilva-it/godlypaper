import Foundation
import GPCore
import Observation

/// Filesystem layout of the library. Injectable root for tests.
public struct LibraryPaths: Sendable {
    public let root: URL

    public init(root: URL? = nil) {
        self.root = root ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GodlyPaper", isDirectory: true)
    }

    public var wallpapers: URL { root.appendingPathComponent("Wallpapers", isDirectory: true) }
    public var galleryCache: URL { root.appendingPathComponent("gallery-cache", isDirectory: true) }
    public var assignmentsFile: URL { root.appendingPathComponent("assignments.json") }

    public func itemFolder(_ id: UUID) -> URL {
        wallpapers.appendingPathComponent(id.uuidString, isDirectory: true)
    }
}

/// Folder-per-item library: each wallpaper lives in `Wallpapers/<uuid>/` with
/// a self-describing `item.json`. The store is a directory scan held in
/// memory; all writes are atomic (temp file + replace).
@MainActor
@Observable
public final class LibraryStore {
    public private(set) var items: [WallpaperItem] = []
    public let paths: LibraryPaths

    public init(paths: LibraryPaths = LibraryPaths()) {
        self.paths = paths
    }

    public func reload() {
        try? FileManager.default.createDirectory(at: paths.wallpapers, withIntermediateDirectories: true)
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: paths.wallpapers,
            includingPropertiesForKeys: nil,
            options: .skipsHiddenFiles
        )) ?? []
        var loaded: [WallpaperItem] = []
        for folder in folders {
            let itemFile = folder.appendingPathComponent("item.json")
            guard let data = try? Data(contentsOf: itemFile),
                  let item = try? Self.decoder.decode(WallpaperItem.self, from: data)
            else { continue } // torn/foreign folder: skip, never crash
            loaded.append(item)
        }
        items = loaded.sorted { $0.addedAt > $1.addedAt }
    }

    public func item(id: UUID) -> WallpaperItem? {
        items.first { $0.id == id }
    }

    public func folderURL(for item: WallpaperItem) -> URL {
        paths.itemFolder(item.id)
    }

    public func entryURL(for item: WallpaperItem) -> URL {
        contained(item.manifest.entry, in: item) ?? paths.itemFolder(item.id)
    }

    public func thumbnailURL(for item: WallpaperItem) -> URL? {
        item.thumbnail.flatMap { contained($0, in: item) }
    }

    /// Defense in depth: a hand-edited or legacy item.json must not point
    /// outside the item's own folder (imports already validate, but files on
    /// disk are user-editable).
    private func contained(_ relativePath: String, in item: WallpaperItem) -> URL? {
        let folder = paths.itemFolder(item.id).standardizedFileURL
        let url = folder.appendingPathComponent(relativePath).standardizedFileURL
        guard url.path.hasPrefix(folder.path + "/") else { return nil }
        return url
    }

    /// Moves a fully-populated staging folder (already containing item.json)
    /// into the library and registers it.
    public func install(stagedFolder: URL, item: WallpaperItem) throws {
        let destination = paths.itemFolder(item.id)
        try? FileManager.default.createDirectory(at: paths.wallpapers, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: stagedFolder, to: destination)
        items.removeAll { $0.id == item.id }
        items.insert(item, at: 0)
    }

    public func delete(_ item: WallpaperItem) {
        try? FileManager.default.removeItem(at: paths.itemFolder(item.id))
        items.removeAll { $0.id == item.id }
    }

    public func updatePropertyValues(_ values: [String: WEPropertyValue], for id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].propertyValues = values
        persist(items[index])
    }

    /// Atomic rewrite of one item's `item.json`.
    public func persist(_ item: WallpaperItem) {
        guard let data = try? Self.encoder.encode(item) else { return }
        let url = paths.itemFolder(item.id).appendingPathComponent("item.json")
        try? data.write(to: url, options: .atomic)
    }

    // item.json uses ISO-8601 dates.
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
