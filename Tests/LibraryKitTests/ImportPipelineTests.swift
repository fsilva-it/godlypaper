import Foundation
import GPCore
import Testing
import ZIPFoundation
@testable import LibraryKit

@MainActor
private func makeStore() throws -> (LibraryStore, URL) {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("gp-lib-test-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return (LibraryStore(paths: LibraryPaths(root: root)), root)
}

@MainActor
private func makePipeline(_ store: LibraryStore) -> ImportPipeline {
    // Video probing stubbed: fixture "videos" are text files.
    ImportPipeline(store: store) { url in
        if ["webm", "mkv"].contains(url.pathExtension.lowercased()) {
            throw ImportError.webMNotSupported
        }
    }
}

@MainActor
@Suite struct ImportPipelineTests {
    @Test func bareVideoIsWrapped() async throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let video = root.appendingPathComponent("Sunset Loop.mp4")
        try Data("fake video".utf8).write(to: video)

        let item = try await makePipeline(store).importURL(video)

        #expect(item.type == .video)
        #expect(item.title == "Sunset Loop")
        #expect(item.manifest.entry == "Sunset Loop.mp4")
        #expect(item.manifest.video?.muted == true)
        #expect(item.contentSizeBytes > 0)
        #expect(FileManager.default.fileExists(
            atPath: store.entryURL(for: item).path))
        #expect(FileManager.default.fileExists(
            atPath: store.folderURL(for: item).appendingPathComponent("item.json").path))
    }

    @Test func webMIsRejectedWithClearError() async throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let video = root.appendingPathComponent("clip.webm")
        try Data("x".utf8).write(to: video)

        await #expect(throws: ImportError.webMNotSupported) {
            _ = try await makePipeline(store).importURL(video)
        }
    }

    @Test func weWebFolderIsConverted() async throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("we-wallpaper", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #"""
        {"title":"Neon City","type":"web","file":"index.html","preview":"preview.jpg",
         "contentrating":"Everyone","tags":["City"],"workshopid":"999",
         "general":{"properties":{"glow":{"type":"slider","value":0.5,"min":0,"max":1}}}}
        """#.write(to: folder.appendingPathComponent("project.json"), atomically: true, encoding: .utf8)
        try "<html></html>".write(to: folder.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        try Data([0xFF, 0xD8]).write(to: folder.appendingPathComponent("preview.jpg"))

        let item = try await makePipeline(store).importURL(folder)

        #expect(item.type == .web)
        #expect(item.title == "Neon City")
        #expect(item.manifest.source?.kind == "we-import")
        #expect(item.manifest.source?.workshopId == "999")
        #expect(item.manifest.contentRating == "everyone")
        #expect(item.manifest.properties?["glow"]?.type == "slider")
        #expect(item.thumbnail == "preview.jpg")
        // Original project.json is preserved in the installed folder.
        #expect(FileManager.default.fileExists(
            atPath: store.folderURL(for: item).appendingPathComponent("project.json").path))
    }

    @Test func weSceneIsRejected() async throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("scene-wp", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #"{"title":"S","type":"scene","file":"scene.pkg"}"#
            .write(to: folder.appendingPathComponent("project.json"), atomically: true, encoding: .utf8)

        await #expect(throws: ImportError.sceneNotSupported) {
            _ = try await makePipeline(store).importURL(folder)
        }
    }

    @Test func manifestPackageFolderInstalls() async throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("pkg", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #"""
        {"schema":1,"id":"aurora-loop","type":"web","title":"Aurora","entry":"index.html",
         "web":{"allowNetwork":false},"license":"CC0-1.0"}
        """#.write(to: folder.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try "<html></html>".write(to: folder.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)

        let item = try await makePipeline(store).importURL(folder)
        #expect(item.manifest.id == "aurora-loop")
        #expect(item.manifest.license == "CC0-1.0")
    }

    @Test func manifestWithTraversalEntryIsRejected() async throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("evil", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #"{"schema":1,"id":"evil-pkg","type":"web","title":"E","entry":"../../outside.html"}"#
            .write(to: folder.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)

        await #expect(throws: ImportError.self) {
            _ = try await makePipeline(store).importURL(folder)
        }
    }

    @Test func zipWithTraversalPathIsRejected() async throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let zipURL = root.appendingPathComponent("evil.godlypaper")
        let archive = try Archive(url: zipURL, accessMode: .create)
        let payload = Data("boom".utf8)
        try archive.addEntry(
            with: "../escape.txt", type: .file,
            uncompressedSize: Int64(payload.count),
            provider: { position, size in
                payload.subdata(in: Int(position)..<Int(position) + size)
            }
        )

        await #expect(throws: ImportError.archiveUnsafe("../escape.txt")) {
            _ = try await makePipeline(store).importURL(zipURL)
        }
    }

    @Test func godlypaperZipInstalls() async throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        // Build a legit package zip.
        let staging = root.appendingPathComponent("stage", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        try #"{"schema":1,"id":"zipped-wp","type":"web","title":"Zipped","entry":"index.html"}"#
            .write(to: staging.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try "<html></html>".write(to: staging.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        let zipURL = root.appendingPathComponent("pack.godlypaper")
        try FileManager.default.zipItem(at: staging, to: zipURL, shouldKeepParent: false)

        let item = try await makePipeline(store).importURL(zipURL)
        #expect(item.manifest.id == "zipped-wp")
        #expect(FileManager.default.fileExists(atPath: store.entryURL(for: item).path))
    }

    @Test func reloadSkipsTornItemJSON() async throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let video = root.appendingPathComponent("good.mp4")
        try Data("v".utf8).write(to: video)
        _ = try await makePipeline(store).importURL(video)

        // A torn/corrupt folder must not take the library down.
        let torn = store.paths.itemFolder(UUID())
        try FileManager.default.createDirectory(at: torn, withIntermediateDirectories: true)
        try Data("{not json".utf8).write(to: torn.appendingPathComponent("item.json"))

        store.reload()
        #expect(store.items.count == 1)
        #expect(store.items[0].title == "good")
    }
}

@MainActor
@Suite struct AssignmentStoreTests {
    @Test func roundTripsThroughDisk() throws {
        let (_, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = LibraryPaths(root: root)
        let store = AssignmentStore(paths: paths)
        let id = UUID()
        store.assignEverywhere(DisplayAssignment(wallpaperID: id, fitMode: .fit))
        store.assign(DisplayAssignment(wallpaperID: id, muted: false), toDisplayKey: "UUID-A")

        let reloaded = AssignmentStore(paths: paths)
        reloaded.load()
        #expect(reloaded.state.mode == .perDisplay)
        #expect(reloaded.state.perDisplay["UUID-A"]?.muted == false)
        #expect(reloaded.state.universal?.fitMode == .fit)
        // Unknown display falls back to universal.
        #expect(reloaded.state.assignment(forDisplayKey: "UUID-B")?.wallpaperID == id)
    }

    @Test func removeWallpaperPrunesEverywhere() throws {
        let (_, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AssignmentStore(paths: LibraryPaths(root: root))
        let a = UUID(), b = UUID()
        store.assignEverywhere(DisplayAssignment(wallpaperID: a))
        store.assign(DisplayAssignment(wallpaperID: b), toDisplayKey: "K")
        store.removeWallpaper(a)
        #expect(store.state.universal == nil)
        #expect(store.referencedWallpaperIDs == [b])
    }
}

@MainActor
@Suite struct ImportHardeningTests {
    @Test func weProjectWithTraversalEntryIsRejected() async throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("evil-we", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #"{"title":"Evil","type":"web","file":"../../../../etc/passwd"}"#
            .write(to: folder.appendingPathComponent("project.json"), atomically: true, encoding: .utf8)

        await #expect(throws: ImportError.self) {
            _ = try await makePipeline(store).importURL(folder)
        }
    }

    @Test func zipDeclaringHugeSizesIsRejected() async throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let zipURL = root.appendingPathComponent("bomb.godlypaper")
        let archive = try Archive(url: zipURL, accessMode: .create)
        // Declares 5 GB uncompressed — over the 4 GB cap — with tiny payload.
        let payload = Data(repeating: 0, count: 64)
        try archive.addEntry(
            with: "big.bin", type: .file,
            uncompressedSize: Int64(5) << 30,
            provider: { position, size in
                payload.subdata(in: Int(position) % 64..<(Int(position) % 64) + min(size, 64 - Int(position) % 64))
            }
        )

        await #expect(throws: ImportError.archiveUnsafe("archive too large")) {
            _ = try await makePipeline(store).importURL(zipURL)
        }
    }

    @Test func finderStyleZipWithMacOSXFolderImports() async throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let staging = root.appendingPathComponent("wp", isDirectory: true)
        try FileManager.default.createDirectory(
            at: staging.appendingPathComponent("__MACOSX"), withIntermediateDirectories: true)
        let inner = staging.appendingPathComponent("My Wallpaper", isDirectory: true)
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        try #"{"schema":1,"id":"finder-zip","type":"web","title":"F","entry":"index.html"}"#
            .write(to: inner.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try "<html></html>".write(to: inner.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        try Data("junk".utf8).write(to: staging.appendingPathComponent("__MACOSX/._x"))
        let zipURL = root.appendingPathComponent("finder.zip")
        try FileManager.default.zipItem(at: staging, to: zipURL, shouldKeepParent: false)

        let item = try await makePipeline(store).importURL(zipURL)
        #expect(item.manifest.id == "finder-zip")
    }

    @Test func folderWithSymlinkIsRejected() async throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("linked", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "<html></html>".write(to: folder.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent("assets"),
            withDestinationURL: FileManager.default.homeDirectoryForCurrentUser
        )

        await #expect(throws: ImportError.self) {
            _ = try await makePipeline(store).importURL(folder)
        }
    }

    @Test func escapedItemJSONPathsAreContained() throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        // Hand-edited item.json pointing outside its folder.
        let manifest = GPManifest(id: "hand-edit", type: .web, title: "H", entry: "index.html")
        var item = WallpaperItem(manifest: manifest)
        item.manifest.entry = "../../outside.html"
        item.thumbnail = "../../../secret.jpg"
        #expect(!store.entryURL(for: item).path.contains("outside"))
        #expect(store.thumbnailURL(for: item) == nil)
    }
}

@MainActor
@Suite struct AssignmentHardeningTests {
    @Test func assignEverywhereClearsStalePerDisplayEntries() throws {
        let (_, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AssignmentStore(paths: LibraryPaths(root: root))
        let a = UUID(), b = UUID()
        store.assign(DisplayAssignment(wallpaperID: a), toDisplayKey: "D2")
        store.assignEverywhere(DisplayAssignment(wallpaperID: b))
        // Later per-display change must not resurrect A on D2.
        store.assign(DisplayAssignment(wallpaperID: b), toDisplayKey: "D1")
        #expect(store.state.assignment(forDisplayKey: "D2")?.wallpaperID == b)
    }

    @Test func perDisplayClearBeatsUniversalFallback() throws {
        let (_, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AssignmentStore(paths: LibraryPaths(root: root))
        let x = UUID()
        store.assignEverywhere(DisplayAssignment(wallpaperID: x))
        store.assign(nil, toDisplayKey: "D2")
        #expect(store.state.assignment(forDisplayKey: "D2") == nil)
        #expect(store.state.assignment(forDisplayKey: "D1")?.wallpaperID == x)
        // Re-assigning clears the tombstone.
        store.assign(DisplayAssignment(wallpaperID: x), toDisplayKey: "D2")
        #expect(store.state.assignment(forDisplayKey: "D2")?.wallpaperID == x)
    }

    @Test func replaceWallpaperRepointsEverywhere() throws {
        let (_, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AssignmentStore(paths: LibraryPaths(root: root))
        let old = UUID(), new = UUID()
        store.assignEverywhere(DisplayAssignment(wallpaperID: old))
        store.assign(DisplayAssignment(wallpaperID: old), toDisplayKey: "D1")
        store.replaceWallpaper(old, with: new)
        #expect(store.state.universal?.wallpaperID == new)
        #expect(store.state.perDisplay["D1"]?.wallpaperID == new)
    }
}
