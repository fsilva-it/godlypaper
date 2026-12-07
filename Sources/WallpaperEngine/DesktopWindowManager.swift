import AppKit
import GPCore

/// Owns one `WallpaperWindow` (+ renderer) per attached display, keyed by
/// `CGDirectDisplayID`. What each display shows is decided by `resolveContent`
/// (wired by the composition root to the assignment store), so per-display
/// wallpapers fall out of the same machinery as "same everywhere".
///
/// Screen-parameter changes are debounced (the notification fires in bursts
/// during hot-plug) and applied incrementally via `TopologyDiff`: removed
/// displays tear down, changed displays reuse their window (no flicker),
/// added displays get a fresh surface.
@MainActor
public final class DesktopWindowManager {
    public struct Surface {
        public let window: WallpaperWindow
        public let renderer: any WallpaperRenderer
        public var snapshot: DisplaySnapshot
        public let content: LoadedContent
    }

    private(set) public var surfaces: [CGDirectDisplayID: Surface] = [:]

    // Wiring points, set by the composition root:
    /// what a display should show (nil = no wallpaper on that display)…
    public var resolveContent: (DisplaySnapshot) -> LoadedContent? = { _ in nil }
    /// …per-surface setup right after install (fit mode, mute, properties)…
    public var configureSurface: (DisplaySnapshot, any WallpaperRenderer) -> Void = { _, _ in }
    /// …notifies occlusion/pause bookkeeping when the surface set changes…
    public var onSurfacesChanged: ([CGDirectDisplayID: NSWindow]) -> Void = { _ in }
    /// …and asks the pause authority for a fresh surface's initial verdict.
    public var shouldStartPaused: (CGDirectDisplayID) -> Bool = { _ in false }

    private let topology: any DisplayTopologyProviding
    private let registry: RendererRegistry
    /// Invalidates in-flight async loads when the world changes under them.
    private var generation = 0
    nonisolated(unsafe) private var screenObserver: NSObjectProtocol?
    private var rebuildWork: DispatchWorkItem?

    public init(
        topology: any DisplayTopologyProviding = ScreenTopologyProvider(),
        registry: RendererRegistry
    ) {
        self.topology = topology
        self.registry = registry
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleReconcile() }
        }
    }

    deinit {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }

    // MARK: - Public surface

    /// Re-evaluates every display against `resolveContent`, tearing down,
    /// rebuilding, or leaving surfaces as needed. The workhorse behind apply,
    /// clear, and assignment changes.
    public func refresh() async {
        generation += 1
        let expected = generation
        let current = topology.current()
        let currentByID = Dictionary(current.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        for (id, surface) in surfaces {
            let snapshot = currentByID[id]
            let desired = snapshot.flatMap { resolveContent($0) }
            if snapshot == nil || desired != surface.content {
                teardownSurface(id)
            }
        }
        for snapshot in current where surfaces[snapshot.id] == nil {
            guard let content = resolveContent(snapshot) else { continue }
            await buildSurface(for: snapshot, content: content, expectedGeneration: expected)
        }
        notifySurfacesChanged()
    }

    public func applyToAll(_ command: RendererCommand) {
        for surface in surfaces.values {
            surface.renderer.apply(command)
        }
    }

    public func apply(_ command: RendererCommand, to displayID: CGDirectDisplayID) {
        surfaces[displayID]?.renderer.apply(command)
    }

    public var hasActiveWallpaper: Bool { !surfaces.isEmpty }

    /// Inputs for the still-frame mitigation.
    public var stillSources: [(snapshot: DisplaySnapshot, renderer: any WallpaperRenderer)] {
        surfaces.values.map { ($0.snapshot, $0.renderer) }
    }

    // MARK: - Reconcile (screen-parameter changes)

    private func scheduleReconcile() {
        rebuildWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            MainActor.assumeIsolated {
                Task { await self.reconcile() }
            }
        }
        rebuildWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func reconcile() async {
        // In-flight buildSurface calls hold pre-change snapshots; invalidate
        // them. Any such display is not yet in `surfaces`, so if it is still
        // attached it shows up below and rebuilds with a fresh snapshot.
        generation += 1
        let expected = generation
        let diff = TopologyDiff.compute(
            old: surfaces.values.map(\.snapshot),
            new: topology.current()
        )
        guard !diff.isEmpty else { return }

        for displayID in diff.removed {
            teardownSurface(displayID)
        }
        for snapshot in diff.changed {
            guard var surface = surfaces[snapshot.id] else { continue }
            // A reused session display ID can belong to a different monitor;
            // assignments are keyed by DisplayKey, so a resize would keep the
            // old monitor's content. Rebuild instead.
            if snapshot.key != surface.snapshot.key {
                teardownSurface(snapshot.id)
                guard let content = resolveContent(snapshot) else { continue }
                await buildSurface(for: snapshot, content: content, expectedGeneration: expected)
                continue
            }
            surface.window.setFrame(snapshot.frame, display: true)
            surface.renderer.resize(to: snapshot.frame.size, scaleFactor: snapshot.scale)
            surface.snapshot = snapshot
            surfaces[snapshot.id] = surface
        }
        for snapshot in diff.added {
            guard let content = resolveContent(snapshot) else { continue }
            await buildSurface(for: snapshot, content: content, expectedGeneration: expected)
        }
        notifySurfacesChanged()
    }

    // MARK: - Surface lifecycle

    private func buildSurface(
        for snapshot: DisplaySnapshot,
        content: LoadedContent,
        expectedGeneration: Int
    ) async {
        guard let renderer = registry.makeRenderer(for: content.type) else {
            NSLog("GodlyPaper: no renderer registered for type \(content.type.rawValue)")
            return
        }
        let startPaused = shouldStartPaused(snapshot.id)
        let window = WallpaperWindow(screenFrame: snapshot.frame)
        let context = RenderContext(
            displayID: snapshot.id,
            size: snapshot.frame.size,
            scale: snapshot.scale,
            initiallyPaused: startPaused
        )
        do {
            try await renderer.load(content, context: context)
        } catch {
            NSLog("GodlyPaper: renderer failed to load \(content.url.lastPathComponent): \(error)")
            renderer.teardown()
            window.close()
            return
        }
        // The world may have moved on while the renderer loaded: superseded
        // generation, a surface that beat us to the slot, or the display
        // itself detached.
        guard generation == expectedGeneration,
              surfaces[snapshot.id] == nil,
              topology.current().contains(where: { $0.id == snapshot.id })
        else {
            renderer.teardown()
            window.close()
            return
        }
        let view = renderer.view
        view.frame = window.contentView?.bounds ?? .zero
        view.autoresizingMask = [.width, .height]
        window.contentView?.addSubview(view)
        window.orderFrontRegardless()
        // Initial sizing pass — hot-plug reconciles call resize(), the first
        // build must too (backing scale for Retina video).
        renderer.resize(to: snapshot.frame.size, scaleFactor: snapshot.scale)
        surfaces[snapshot.id] = Surface(
            window: window, renderer: renderer, snapshot: snapshot, content: content
        )
        drainEvents(from: renderer, displayID: snapshot.id)
        configureSurface(snapshot, renderer)
        // Re-read the verdict — it may have flipped while the renderer loaded
        // (the pre-await capture only seeds RenderContext.initiallyPaused).
        renderer.apply(shouldStartPaused(snapshot.id) ? .pause : .play)
    }

    /// Renderer events surface in the unified log for diagnostics; the
    /// stream ends at teardown, ending the task.
    private func drainEvents(from renderer: any WallpaperRenderer, displayID: CGDirectDisplayID) {
        let events = renderer.events
        Task {
            for await event in events {
                switch event {
                case .log(let level, let message):
                    NSLog("GodlyPaper[display %u] page %@: %@", displayID, level, message)
                case .failed(let message):
                    NSLog("GodlyPaper[display %u] renderer failed: %@", displayID, message)
                case .stalled, .unrecoverable:
                    NSLog("GodlyPaper[display %u] renderer event: \(event)", displayID)
                case .loaded, .recovered:
                    break
                }
            }
        }
    }

    private func teardownSurface(_ displayID: CGDirectDisplayID) {
        guard let surface = surfaces.removeValue(forKey: displayID) else { return }
        surface.renderer.teardown()
        surface.window.orderOut(nil)
        surface.window.close()
    }

    private func teardownAll() {
        for id in Array(surfaces.keys) { teardownSurface(id) }
    }

    private func notifySurfacesChanged() {
        onSurfacesChanged(surfaces.mapValues { $0.window as NSWindow })
    }
}
