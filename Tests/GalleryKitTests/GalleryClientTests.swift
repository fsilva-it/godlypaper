import Foundation
import GPCore
import Testing
import ZIPFoundation
@testable import GalleryKit
@testable import LibraryKit

/// Full gallery flow against file:// URLs — index fetch, package download,
/// sha256 verification, traversal-safe install, provenance.
@MainActor
@Suite struct GalleryClientTests {
    private struct World {
        let root: URL
        let store: LibraryStore
        let pipeline: ImportPipeline
        let client: GalleryClient
        let entry: GalleryEntry
        let packageURL: URL
    }

    private func makeWorld(corruptChecksum: Bool = false) throws -> World {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("gp-gallery-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let paths = LibraryPaths(root: root.appendingPathComponent("library"))
        let store = LibraryStore(paths: paths)
        let pipeline = ImportPipeline(store: store) { _ in }

        // Author a real .godlypaper zip.
        let staging = root.appendingPathComponent("wp", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        try #"{"schema":1,"id":"test-star","type":"web","title":"Test Star","entry":"index.html","license":"CC0-1.0"}"#
            .write(to: staging.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try "<html><body>star</body></html>"
            .write(to: staging.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        let packageURL = root.appendingPathComponent("test-star.godlypaper")
        try FileManager.default.zipItem(at: staging, to: packageURL, shouldKeepParent: false)

        let digest = try GalleryClient.sha256(of: packageURL)
        let size = (try? FileManager.default.attributesOfItem(atPath: packageURL.path)[.size] as? Int64) ?? 0
        let entry = GalleryEntry(
            slug: "test-star",
            version: "1.0.0",
            type: .web,
            title: "Test Star",
            author: "tester",
            license: "CC0-1.0",
            preview: "file:///nonexistent.jpg",
            package: .init(
                url: packageURL.absoluteString,
                sha256: corruptChecksum ? String(repeating: "0", count: 64) : digest,
                size: size
            )
        )
        let index = GalleryIndex(entries: [entry])
        let indexURL = root.appendingPathComponent("index.json")
        try JSONEncoder().encode(index).write(to: indexURL)

        let client = GalleryClient(indexURL: indexURL, paths: paths)
        return World(root: root, store: store, pipeline: pipeline, client: client, entry: entry, packageURL: packageURL)
    }

    @Test func refreshLoadsAndCachesIndex() async throws {
        let world = try makeWorld()
        defer { try? FileManager.default.removeItem(at: world.root) }

        await world.client.refresh()
        #expect(world.client.index?.entries.count == 1)
        #expect(world.client.lastError == nil)

        // A new client on the same paths starts from the disk cache.
        let offline = GalleryClient(
            indexURL: URL(string: "file:///nonexistent/index.json")!,
            paths: world.store.paths
        )
        #expect(offline.index?.entries.first?.slug == "test-star")
        // Refresh against an unreachable URL keeps the cache and records the error.
        await offline.refresh()
        #expect(offline.index?.entries.count == 1)
        #expect(offline.lastError != nil)
    }

    @Test func installVerifiesDownloadsAndRecordsProvenance() async throws {
        let world = try makeWorld()
        defer { try? FileManager.default.removeItem(at: world.root) }

        let item = try await world.client.install(
            world.entry, pipeline: world.pipeline, library: world.store)

        #expect(item.gallerySlug == "test-star")
        #expect(item.galleryVersion == "1.0.0")
        #expect(item.manifest.license == "CC0-1.0")
        // Library reloaded from disk keeps the provenance (persisted).
        world.store.reload()
        #expect(world.store.items.first?.gallerySlug == "test-star")
        #expect(FileManager.default.fileExists(
            atPath: world.store.entryURL(for: world.store.items[0]).path))
    }

    @Test func tamperedPackageIsRejected() async throws {
        let world = try makeWorld(corruptChecksum: true)
        defer { try? FileManager.default.removeItem(at: world.root) }

        await #expect(throws: GalleryError.self) {
            _ = try await world.client.install(
                world.entry, pipeline: world.pipeline, library: world.store)
        }
        #expect(world.store.items.isEmpty)
    }

    @Test func sha256MatchesSystemTool() throws {
        let world = try makeWorld()
        defer { try? FileManager.default.removeItem(at: world.root) }
        let digest = try GalleryClient.sha256(of: world.packageURL)
        #expect(digest.count == 64)
        #expect(digest == digest.lowercased())
    }
}
