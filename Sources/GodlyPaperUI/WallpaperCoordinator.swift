import AppKit
import GPCore
import LibraryKit
import Observation
import WallpaperEngine

/// Glue between the library/assignments and the engine: resolves what each
/// display shows, configures freshly-built surfaces (fit, mute, properties),
/// and turns user actions (apply/clear/edit) into engine refreshes.
@MainActor
@Observable
public final class WallpaperCoordinator {
    public enum ApplyTarget: Equatable {
        case allDisplays
        case display(String)   // DisplayKey.rawValue
    }

    private let library: LibraryStore
    private let assignments: AssignmentStore
    private let windowManager: DesktopWindowManager

    public init(
        library: LibraryStore,
        assignments: AssignmentStore,
        windowManager: DesktopWindowManager
    ) {
        self.library = library
        self.assignments = assignments
        self.windowManager = windowManager

        windowManager.resolveContent = { [weak self] snapshot in
            self?.content(for: snapshot)
        }
        windowManager.configureSurface = { [weak self] snapshot, renderer in
            self?.configure(renderer, for: snapshot)
        }
    }

    /// Load persisted state and bring the desktop up.
    public func start() async {
        library.reload()
        assignments.load()
        pruneDanglingAssignments()
        await windowManager.refresh()
    }

    // MARK: - Queries

    public func item(for assignment: DisplayAssignment?) -> WallpaperItem? {
        assignment.flatMap { library.item(id: $0.wallpaperID) }
    }

    public func assignedItem(forDisplayKey key: String) -> WallpaperItem? {
        item(for: assignments.state.assignment(forDisplayKey: key))
    }

    /// Menu-bar headline: single title, or a per-display summary.
    public var activeDescription: String? {
        let state = assignments.state
        switch state.mode {
        case .sameOnAll:
            return item(for: state.universal)?.title
        case .perDisplay:
            let titles = Set(state.perDisplay.values.compactMap { library.item(id: $0.wallpaperID)?.title })
            if titles.isEmpty { return item(for: state.universal)?.title }
            return titles.count == 1 ? titles.first : "\(titles.count) wallpapers"
        }
    }

    public var hasActiveWallpaper: Bool {
        !assignments.referencedWallpaperIDs.isEmpty
    }

    // MARK: - Actions

    public func apply(_ item: WallpaperItem, to target: ApplyTarget) async {
        let assignment = DisplayAssignment(wallpaperID: item.id)
        switch target {
        case .allDisplays:
            assignments.assignEverywhere(assignment)
        case .display(let key):
            assignments.assign(assignment, toDisplayKey: key)
        }
        await windowManager.refresh()
    }

    public func clearAll() async {
        assignments.assignEverywhere(nil)
        // Same refresh path as every other mutation — never touches the
        // resolver wiring.
        await windowManager.refresh()
    }

    public func clearDisplay(_ key: String) async {
        assignments.assign(nil, toDisplayKey: key)
        await windowManager.refresh()
    }

    public func delete(_ item: WallpaperItem) async {
        assignments.removeWallpaper(item.id)
        library.delete(item)
        await windowManager.refresh()
    }

    /// Gallery update: re-point assignments at the new version, carry the
    /// user's property edits over, and drop the old copy.
    public func replace(_ old: WallpaperItem, with new: WallpaperItem) async {
        if let edits = old.propertyValues, !edits.isEmpty {
            library.updatePropertyValues(edits, for: new.id)
        }
        assignments.replaceWallpaper(old.id, with: new.id)
        library.delete(old)
        await windowManager.refresh()
    }

    /// Live property edit: persists to the item and applies to every display
    /// currently showing it.
    public func updateProperties(_ values: [String: WEPropertyValue], for item: WallpaperItem) {
        library.updatePropertyValues(values, for: item.id)
        let entry = library.entryURL(for: item).standardizedFileURL
        for surface in windowManager.surfaces.values
        where surface.content.url.standardizedFileURL == entry {
            surface.renderer.apply(.applyProperties(values))
        }
    }

    public func setFitMode(_ fit: FitMode, forDisplayKey key: String) async {
        guard var assignment = assignments.state.assignment(forDisplayKey: key) else { return }
        assignment.fitMode = fit
        assignments.assign(assignment, toDisplayKey: key)
        for surface in windowManager.surfaces.values
        where surface.snapshot.key.rawValue == key {
            surface.renderer.apply(.setFitMode(fit))
        }
    }

    // MARK: - Engine wiring

    private func content(for snapshot: DisplaySnapshot) -> LoadedContent? {
        guard let assignment = assignments.state.assignment(forDisplayKey: snapshot.key.rawValue),
              let item = library.item(id: assignment.wallpaperID)
        else { return nil }
        let entry = library.entryURL(for: item)
        guard FileManager.default.fileExists(atPath: entry.path) else { return nil }
        return LoadedContent(
            type: item.type,
            url: entry,
            properties: item.effectivePropertyValues.isEmpty ? nil : item.effectivePropertyValues
        )
    }

    private func configure(_ renderer: any WallpaperRenderer, for snapshot: DisplaySnapshot) {
        guard let assignment = assignments.state.assignment(forDisplayKey: snapshot.key.rawValue)
        else { return }
        let item = library.item(id: assignment.wallpaperID)
        let fit = assignment.fitMode ?? item?.manifest.fit ?? .fill
        renderer.apply(.setFitMode(fit))
        let muted = assignment.muted ?? item?.manifest.video?.muted ?? true
        renderer.apply(.setMuted(muted))
    }

    private func pruneDanglingAssignments() {
        for id in assignments.referencedWallpaperIDs where library.item(id: id) == nil {
            assignments.removeWallpaper(id)
        }
    }
}
