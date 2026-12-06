import Foundation
import GPCore
import Observation

/// What one display shows. Keys are stable display-UUID strings (the engine's
/// `DisplayKey.rawValue`) so assignments survive replug and reboot.
public struct DisplayAssignment: Codable, Sendable, Equatable {
    public var wallpaperID: UUID
    public var fitMode: FitMode?
    public var muted: Bool?

    public init(wallpaperID: UUID, fitMode: FitMode? = nil, muted: Bool? = nil) {
        self.wallpaperID = wallpaperID
        self.fitMode = fitMode
        self.muted = muted
    }
}

public struct AssignmentState: Codable, Sendable, Equatable {
    public enum Mode: String, Codable, Sendable {
        case sameOnAll
        case perDisplay
    }

    public var mode: Mode = .sameOnAll
    public var universal: DisplayAssignment?
    public var perDisplay: [String: DisplayAssignment] = [:]
    /// Explicitly-cleared displays: beats the universal fallback, so "blank
    /// this one screen" is representable.
    public var cleared: Set<String> = []

    public init() {}

    enum CodingKeys: String, CodingKey {
        case mode, universal, perDisplay, cleared
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mode = try container.decodeIfPresent(Mode.self, forKey: .mode) ?? .sameOnAll
        universal = try container.decodeIfPresent(DisplayAssignment.self, forKey: .universal)
        perDisplay = try container.decodeIfPresent(
            [String: DisplayAssignment].self, forKey: .perDisplay) ?? [:]
        // Older assignments.json files lack this field.
        cleared = try container.decodeIfPresent(Set<String>.self, forKey: .cleared) ?? []
    }

    public func assignment(forDisplayKey key: String) -> DisplayAssignment? {
        switch mode {
        case .sameOnAll:
            return universal
        case .perDisplay:
            if cleared.contains(key) { return nil }
            return perDisplay[key] ?? universal
        }
    }
}

/// Persistence + mutation for per-display assignments (`assignments.json`,
/// atomic writes).
@MainActor
@Observable
public final class AssignmentStore {
    public private(set) var state = AssignmentState()
    private let fileURL: URL

    public init(paths: LibraryPaths = LibraryPaths()) {
        self.fileURL = paths.assignmentsFile
    }

    public func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? LibraryStore.decoder.decode(AssignmentState.self, from: data)
        else { return }
        state = decoded
    }

    public func assignEverywhere(_ assignment: DisplayAssignment?) {
        state.mode = .sameOnAll
        state.universal = assignment
        // Stale per-display entries would silently resurrect old wallpapers
        // on the next mode flip.
        state.perDisplay = [:]
        state.cleared = []
        save()
    }

    public func assign(_ assignment: DisplayAssignment?, toDisplayKey key: String) {
        state.mode = .perDisplay
        if let assignment {
            state.perDisplay[key] = assignment
            state.cleared.remove(key)
        } else {
            state.perDisplay.removeValue(forKey: key)
            state.cleared.insert(key)
        }
        save()
    }

    /// Drops references to a deleted wallpaper.
    public func removeWallpaper(_ id: UUID) {
        if state.universal?.wallpaperID == id { state.universal = nil }
        state.perDisplay = state.perDisplay.filter { $0.value.wallpaperID != id }
        save()
    }

    /// Re-points every reference from `old` to `new` (gallery updates).
    public func replaceWallpaper(_ old: UUID, with new: UUID) {
        if state.universal?.wallpaperID == old { state.universal?.wallpaperID = new }
        for (key, value) in state.perDisplay where value.wallpaperID == old {
            state.perDisplay[key]?.wallpaperID = new
        }
        save()
    }

    public var referencedWallpaperIDs: Set<UUID> {
        var ids = Set(state.perDisplay.values.map(\.wallpaperID))
        if let universal = state.universal { ids.insert(universal.wallpaperID) }
        return ids
    }

    private func save() {
        guard let data = try? LibraryStore.encoder.encode(state) else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
