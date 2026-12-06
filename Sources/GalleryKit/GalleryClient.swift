import CryptoKit
import Foundation
import GPCore
import LibraryKit
import Observation

public enum GalleryError: Error, Equatable {
    case badResponse(Int)
    case checksumMismatch(expected: String, actual: String)
    case indexUnavailable(String)
}

/// Fetches and caches the gallery index (single JSON on a CDN — GitHub Pages
/// in production; any URL, including file://, works). ETag-validated; the app
/// stays fully functional offline on the cached copy.
@MainActor
@Observable
public final class GalleryClient {
    public private(set) var index: GalleryIndex?
    public private(set) var isRefreshing = false
    public private(set) var lastError: String?

    public var indexURL: URL
    private let cacheDirectory: URL
    private let session: URLSession

    public static let defaultIndexURL = URL(string: "https://fsilva-it.github.io/godlypaper-gallery/index.json")!

    /// Production index is a few hundred KB at most; anything near this is hostile.
    static let maxIndexBytes = 5 << 20
    /// Matches gallery CI's largest allowed package (150 MB video).
    static let maxPackageBytes: Int64 = 150 << 20

    public init(
        indexURL: URL = GalleryClient.defaultIndexURL,
        paths: LibraryPaths = LibraryPaths(),
        session: URLSession = .shared
    ) {
        self.indexURL = indexURL
        self.cacheDirectory = paths.galleryCache
        self.session = session
        loadCache()
    }

    public func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }
        var request = URLRequest(url: indexURL)
        if let etag = try? String(contentsOf: etagFile, encoding: .utf8) {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse {
                if http.statusCode == 304 { lastError = nil; return }
                guard (200..<300).contains(http.statusCode) else {
                    throw GalleryError.badResponse(http.statusCode)
                }
            }
            guard data.count <= Self.maxIndexBytes else {
                throw GalleryError.indexUnavailable("index too large")
            }
            var decoded = try JSONDecoder().decode(GalleryIndex.self, from: data)
            decoded = sanitized(decoded)
            index = decoded
            lastError = nil
            try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            try? data.write(to: cacheFile, options: .atomic)
            // Only pin the ETag once the payload proved decodable — otherwise
            // a bad publish would 304 us into a permanently stale gallery.
            if let etag = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "ETag") {
                try? etag.write(to: etagFile, atomically: true, encoding: .utf8)
            }
        } catch {
            // Offline / unreachable: keep whatever the cache gave us.
            lastError = String(describing: error)
        }
    }

    /// Drops tombstoned slugs and entries whose asset URLs fail the scheme
    /// allowlist (https always; file: only for file:-hosted indexes, i.e.
    /// self-hosted galleries and tests).
    private func sanitized(_ index: GalleryIndex) -> GalleryIndex {
        var result = index
        let tombstones = Set(index.removed ?? [])
        result.entries = index.entries.filter { entry in
            guard !tombstones.contains(entry.slug) else { return false }
            guard entry.slug.range(of: "^[a-z0-9][a-z0-9-]{2,63}$", options: .regularExpression) != nil
            else { return false }
            guard allowedAssetURL(entry.package.url) != nil else { return false }
            return true
        }
        return result
    }

    func allowedAssetURL(_ string: String) -> URL? {
        guard let url = URL(string: string), let scheme = url.scheme?.lowercased() else { return nil }
        guard scheme == "https" || (scheme == "file" && indexURL.isFileURL) else { return nil }
        return url
    }

    // MARK: - Download + verify + install

    /// Downloads the entry's package, verifies its sha256, and imports it
    /// into the library with gallery provenance.
    public func install(
        _ entry: GalleryEntry,
        pipeline: ImportPipeline,
        library: LibraryStore
    ) async throws -> WallpaperItem {
        // The index is remote input: enforce the published slug grammar
        // before any filesystem work (the slug becomes a path component).
        guard entry.slug.range(of: "^[a-z0-9][a-z0-9-]{2,63}$", options: .regularExpression) != nil else {
            throw GalleryError.indexUnavailable("bad slug")
        }
        guard let packageURL = allowedAssetURL(entry.package.url) else {
            throw GalleryError.indexUnavailable("bad package url")
        }
        guard entry.package.size > 0, entry.package.size <= Self.maxPackageBytes else {
            throw GalleryError.indexUnavailable("bad package size")
        }
        let (tempFile, response) = try await session.download(from: packageURL)
        defer { try? FileManager.default.removeItem(at: tempFile) }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw GalleryError.badResponse(http.statusCode)
        }
        let downloadedSize = (try? FileManager.default
            .attributesOfItem(atPath: tempFile.path)[.size] as? Int64) ?? 0
        guard downloadedSize <= Self.maxPackageBytes else {
            throw GalleryError.indexUnavailable("package exceeds size limit")
        }
        let actual = try Self.sha256(of: tempFile)
        guard actual == entry.package.sha256.lowercased() else {
            throw GalleryError.checksumMismatch(expected: entry.package.sha256.lowercased(), actual: actual)
        }
        // ImportPipeline dispatches archives by extension.
        let renamed = tempFile.deletingLastPathComponent()
            .appendingPathComponent("\(entry.slug).godlypaper")
        try? FileManager.default.removeItem(at: renamed)
        try FileManager.default.moveItem(at: tempFile, to: renamed)
        defer { try? FileManager.default.removeItem(at: renamed) }

        var item = try await pipeline.importURL(renamed)
        item.gallerySlug = entry.slug
        item.galleryVersion = entry.version
        library.persist(item)
        library.reload()
        return item
    }

    /// Streamed file hash (packages can be ~150 MB; never load them whole).
    nonisolated static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Cache

    private var cacheFile: URL { cacheDirectory.appendingPathComponent("index.json") }
    private var etagFile: URL { cacheDirectory.appendingPathComponent("index.etag") }

    private func loadCache() {
        guard let data = try? Data(contentsOf: cacheFile),
              let decoded = try? JSONDecoder().decode(GalleryIndex.self, from: data)
        else { return }
        index = sanitized(decoded)
    }
}
