import AVFoundation
import Foundation
import GPCore
import ImageIO
import UniformTypeIdentifiers
import ZIPFoundation

public enum ImportError: Error, Equatable {
    case unsupportedFile(String)
    case videoNotPlayable(String)
    case webMNotSupported
    case entryMissing(String)
    case sceneNotSupported
    case manifestInvalid(String)
    case archiveUnsafe(String)
}

/// Normalizes every import path into a library item folder:
///
/// 1. `.godlypaper` zip / folder with `manifest.json`
/// 2. Wallpaper Engine wallpaper (`project.json` + entry) — auto-converted
/// 3. Bare `.mp4/.mov/.m4v` — wrapped
/// 4. Folder (or bare `.html`) — wrapped as web
///
/// Work happens in a staging directory; only a fully-populated folder
/// (content + thumbnail + item.json) is moved into the library.
@MainActor
public struct ImportPipeline {
    private let store: LibraryStore
    /// Injectable for tests (default probes with AVFoundation).
    private let validateVideo: @Sendable (URL) async throws -> Void

    public init(
        store: LibraryStore,
        validateVideo: (@Sendable (URL) async throws -> Void)? = nil
    ) {
        self.store = store
        self.validateVideo = validateVideo ?? { url in
            if url.pathExtension.lowercased() == "webm" || url.pathExtension.lowercased() == "mkv" {
                throw ImportError.webMNotSupported
            }
            guard (try? await AVURLAsset(url: url).load(.isPlayable)) == true else {
                throw ImportError.videoNotPlayable(url.lastPathComponent)
            }
        }
    }

    private static let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]

    /// Entry point for pickers, drag-and-drop, and `.godlypaper` double-click.
    public func importURL(_ url: URL) async throws -> WallpaperItem {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw ImportError.unsupportedFile(url.lastPathComponent)
        }
        if isDirectory.boolValue {
            return try await importFolder(url)
        }
        switch url.pathExtension.lowercased() {
        case "godlypaper", "zip":
            return try await importArchive(url)
        case let ext where Self.videoExtensions.contains(ext):
            return try await importBareVideo(url)
        case "webm", "mkv":
            throw ImportError.webMNotSupported
        case "html", "htm":
            return try await importBareHTML(url)
        default:
            throw ImportError.unsupportedFile(url.lastPathComponent)
        }
    }

    // MARK: - Path 1: package (folder or archive)

    private func importFolder(_ folder: URL) async throws -> WallpaperItem {
        let manifestURL = folder.appendingPathComponent("manifest.json")
        if FileManager.default.fileExists(atPath: manifestURL.path) {
            let manifest: GPManifest
            do {
                manifest = try GPManifest.parse(fileURL: manifestURL)
            } catch {
                throw ImportError.manifestInvalid(String(describing: error))
            }
            return try await install(copying: folder, manifest: manifest)
        }
        let projectURL = folder.appendingPathComponent("project.json")
        if FileManager.default.fileExists(atPath: projectURL.path) {
            return try await importWEFolder(folder, projectURL: projectURL)
        }
        if FileManager.default.fileExists(atPath: folder.appendingPathComponent("index.html").path) {
            return try await install(
                copying: folder,
                manifest: wrapManifest(title: folder.lastPathComponent, type: .web, entry: "index.html")
            )
        }
        throw ImportError.unsupportedFile(folder.lastPathComponent)
    }

    private func importArchive(_ archive: URL) async throws -> WallpaperItem {
        let staging = try makeStagingDir()
        defer { try? FileManager.default.removeItem(at: staging) }
        try Self.safeUnzip(archive, to: staging)
        // Manifest at root, or a single wrapping folder.
        let root: URL
        if FileManager.default.fileExists(atPath: staging.appendingPathComponent("manifest.json").path)
            || FileManager.default.fileExists(atPath: staging.appendingPathComponent("project.json").path)
            || FileManager.default.fileExists(atPath: staging.appendingPathComponent("index.html").path) {
            root = staging
        } else {
            let children = ((try? FileManager.default.contentsOfDirectory(
                at: staging, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? [])
                .filter { $0.lastPathComponent != "__MACOSX" } // Finder zip artifact
            guard children.count == 1,
                  (try? children[0].resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            else { throw ImportError.unsupportedFile(archive.lastPathComponent) }
            root = children[0]
        }
        return try await importFolder(root)
    }

    // MARK: - Path 2: Wallpaper Engine

    private func importWEFolder(_ folder: URL, projectURL: URL) async throws -> WallpaperItem {
        let project = try WEProject.parse(fileURL: projectURL)
        let weType = project.type?.lowercased() ?? "web"
        guard weType == "web" || weType == "video" else {
            throw ImportError.sceneNotSupported
        }
        let fallbackEntry = weType == "video" ? "video.mp4" : "index.html"
        let manifest = GPManifest.fromWEProject(
            project,
            id: Self.slug(from: project.title ?? folder.lastPathComponent),
            fallbackEntry: fallbackEntry
        )
        // WE metadata is untrusted input: same structural checks as manifest.json.
        do {
            try manifest.validate()
        } catch {
            throw ImportError.manifestInvalid(String(describing: error))
        }
        guard FileManager.default.fileExists(
            atPath: folder.appendingPathComponent(manifest.entry).path
        ) else { throw ImportError.entryMissing(manifest.entry) }
        if manifest.type == .video {
            try await validateVideo(folder.appendingPathComponent(manifest.entry))
        }
        return try await install(copying: folder, manifest: manifest)
    }

    // MARK: - Paths 3/4: bare files

    private func importBareVideo(_ file: URL) async throws -> WallpaperItem {
        try await validateVideo(file)
        let staging = try makeStagingDir()
        // No-op on success (install moves the folder); reclaims it on throw.
        defer { try? FileManager.default.removeItem(at: staging) }
        let entry = file.lastPathComponent
        try FileManager.default.copyItem(at: file, to: staging.appendingPathComponent(entry))
        let manifest = wrapManifest(
            title: file.deletingPathExtension().lastPathComponent,
            type: .video,
            entry: entry
        )
        return try await finishInstall(staging: staging, manifest: manifest)
    }

    private func importBareHTML(_ file: URL) async throws -> WallpaperItem {
        let staging = try makeStagingDir()
        defer { try? FileManager.default.removeItem(at: staging) }
        try FileManager.default.copyItem(at: file, to: staging.appendingPathComponent("index.html"))
        let manifest = wrapManifest(
            title: file.deletingPathExtension().lastPathComponent,
            type: .web,
            entry: "index.html"
        )
        return try await finishInstall(staging: staging, manifest: manifest)
    }

    // MARK: - Shared install machinery

    private func install(copying sourceFolder: URL, manifest: GPManifest) async throws -> WallpaperItem {
        guard FileManager.default.fileExists(
            atPath: sourceFolder.appendingPathComponent(manifest.entry).path
        ) else { throw ImportError.entryMissing(manifest.entry) }
        if manifest.type == .video {
            try await validateVideo(sourceFolder.appendingPathComponent(manifest.entry))
        }
        let staging = try makeStagingDir()
        defer { try? FileManager.default.removeItem(at: staging) }
        try FileManager.default.removeItem(at: staging)
        try FileManager.default.copyItem(at: sourceFolder, to: staging)
        // Folder imports get the same containment guarantee as safeUnzip.
        try Self.rejectSymlinks(in: staging)
        return try await finishInstall(staging: staging, manifest: manifest)
    }

    private func finishInstall(staging: URL, manifest: GPManifest) async throws -> WallpaperItem {
        var item = WallpaperItem(manifest: manifest)
        item.thumbnail = await Self.ensureThumbnail(in: staging, manifest: manifest)
        item.contentSizeBytes = Self.folderSize(staging)
        let data = try LibraryStore.encoder.encode(item)
        try data.write(to: staging.appendingPathComponent("item.json"), options: .atomic)
        try store.install(stagedFolder: staging, item: item)
        return item
    }

    private func wrapManifest(title: String, type: WallpaperType, entry: String) -> GPManifest {
        GPManifest(
            id: Self.slug(from: title),
            type: type,
            title: title,
            entry: entry,
            fit: type == .video ? .fill : nil,
            video: type == .video ? .init(muted: true) : nil,
            web: type == .web ? .init(allowNetwork: false) : nil,
            source: .init(kind: "original")
        )
    }

    private func makeStagingDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("godlypaper-import-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: - Helpers (nonisolated, testable)

    /// Traversal-safe extraction: rejects absolute paths, `..` components,
    /// symlinks, and archives that declare or expand beyond sane limits.
    static let maxExtractedBytes: UInt64 = 4 << 30 // 4 GB
    static let maxEntryCount = 10_000

    static func safeUnzip(_ archive: URL, to destination: URL) throws {
        let zip = try Archive(url: archive, accessMode: .read)
        var declaredBytes: UInt64 = 0
        var entryCount = 0
        for entry in zip {
            let path = entry.path
            if path.hasPrefix("/") || path.split(separator: "/").contains("..") {
                throw ImportError.archiveUnsafe(path)
            }
            if entry.type == .symlink {
                throw ImportError.archiveUnsafe("symlink: \(path)")
            }
            entryCount += 1
            declaredBytes += entry.uncompressedSize
            guard entryCount <= Self.maxEntryCount, declaredBytes <= Self.maxExtractedBytes else {
                throw ImportError.archiveUnsafe("archive too large")
            }
        }
        try FileManager.default.unzipItem(at: archive, to: destination)
        // Entry headers can understate sizes; verify what actually landed.
        guard UInt64(folderSize(destination)) <= Self.maxExtractedBytes else {
            try? FileManager.default.removeItem(at: destination)
            throw ImportError.archiveUnsafe("archive expanded beyond limit")
        }
    }

    /// Folder imports get the same containment guarantee as `safeUnzip`:
    /// no symlinks may enter the library.
    static func rejectSymlinks(in folder: URL) throws {
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey]
        guard let enumerator = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: Array(keys)) else { return }
        for case let url as URL in enumerator {
            if (try? url.resourceValues(forKeys: keys))?.isSymbolicLink == true {
                throw ImportError.archiveUnsafe("symlink: \(url.lastPathComponent)")
            }
        }
    }

    static func slug(from title: String) -> String {
        let base = title.lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let clipped = String(base.prefix(48))
        let suffix = String(UUID().uuidString.prefix(8)).lowercased()
        return clipped.count >= 3 ? "\(clipped)-\(suffix)" : "wallpaper-\(suffix)"
    }

    static func folderSize(_ folder: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: Array(keys)) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: keys),
                  values.isRegularFile == true else { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }

    /// Guarantees a thumbnail where possible: manifest preview if present,
    /// else a generated video frame. Web wallpapers without a preview get one
    /// lazily from the live renderer's first still.
    static func ensureThumbnail(in folder: URL, manifest: GPManifest) async -> String? {
        if let preview = manifest.preview,
           FileManager.default.fileExists(atPath: folder.appendingPathComponent(preview).path) {
            return preview
        }
        guard manifest.type == .video else { return nil }
        let entry = folder.appendingPathComponent(manifest.entry)
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: entry))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 1280)
        let time = CMTime(seconds: 1.0, preferredTimescale: 600)
        guard let cgImage = try? await generator.image(at: time).image else { return nil }
        let name = "thumbnail.jpg"
        guard writeJPEG(cgImage, to: folder.appendingPathComponent(name)) else { return nil }
        return name
    }

    /// ImageIO keeps LibraryKit AppKit-free.
    static func writeJPEG(_ image: CGImage, to url: URL, quality: Double = 0.85) -> Bool {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.jpeg.identifier as CFString, 1, nil
        ) else { return false }
        CGImageDestinationAddImage(
            destination, image,
            [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        )
        return CGImageDestinationFinalize(destination)
    }
}
