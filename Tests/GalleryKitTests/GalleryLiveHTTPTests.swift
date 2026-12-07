import Foundation
import GPCore
import Testing
@testable import GalleryKit
@testable import LibraryKit

/// Opt-in end-to-end test against a real HTTP gallery. Serve one (e.g.
/// `cd gallery-repo/site && python3 -m http.server 8787`) and run:
/// `GP_GALLERY_E2E_URL=http://localhost:8787/index.json Scripts/test.sh`
private let liveURL: URL? =
    ProcessInfo.processInfo.environment["GP_GALLERY_E2E_URL"].flatMap(URL.init(string:))

@MainActor
@Suite struct GalleryLiveHTTPTests {

    @Test(.enabled(if: liveURL != nil))
    func refreshAndInstallOverHTTP() async throws {
        let indexURL = try #require(liveURL)
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("gp-live-e2e-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = LibraryPaths(root: root)
        let store = LibraryStore(paths: paths)
        let pipeline = ImportPipeline(store: store)
        let client = GalleryClient(indexURL: indexURL, paths: paths)

        await client.refresh()
        let index = try #require(client.index, "no index: \(client.lastError ?? "?")")
        #expect(!index.entries.isEmpty)

        // Install one web and one video entry end-to-end over HTTP.
        for type in [WallpaperType.web, .video] {
            guard let entry = index.entries.first(where: { $0.type == type }) else { continue }
            let item = try await client.install(entry, pipeline: pipeline, library: store)
            #expect(item.gallerySlug == entry.slug)
            #expect(FileManager.default.fileExists(atPath: store.entryURL(for: item).path))
        }
        store.reload()
        #expect(store.items.contains { $0.gallerySlug != nil })
    }
}
