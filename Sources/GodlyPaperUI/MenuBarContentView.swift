import AppKit
import GPCore
import LibraryKit
import SwiftUI
import UniformTypeIdentifiers
import WallpaperEngine

/// Contents of the menu-bar extra: current status with the *why* of any
/// pause, quick apply, and the library window entry point.
public struct MenuBarContentView: View {
    @Bindable private var model: MenuBarModel
    @Environment(\.openWindow) private var openWindow

    public init(model: MenuBarModel) {
        self.model = model
    }

    public var body: some View {
        Group {
            if let title = model.activeWallpaperTitle {
                Text(model.statusLine(for: title))
                Button(model.isManuallyPaused ? "Resume" : "Pause") {
                    model.togglePaused()
                }
                Button("Clear Wallpaper") {
                    model.clearWallpaper()
                }
                Divider()
            }
            Button("Open Library…") {
                openWindow(id: "library")
                NSApp.activate(ignoringOtherApps: true)
            }
            Button("Choose Video…") {
                model.chooseVideo()
            }
            Button("Choose Web Wallpaper…") {
                model.chooseWebWallpaper()
            }
            Divider()
            if let checkForUpdates = model.checkForUpdates {
                Button("Check for Updates…") { checkForUpdates() }
            }
            Button("Quit GodlyPaper") {
                NSApp.terminate(nil)
            }
        }
    }
}

/// Menu-bar state + actions. Quick-choose imports into the library and
/// applies everywhere; play/pause flows through `PauseController` (the menu
/// only toggles the `.manual` reason).
@MainActor
@Observable
public final class MenuBarModel {
    private let coordinator: WallpaperCoordinator
    private let importPipeline: ImportPipeline
    private let settings: AppSettings
    private let pauseController: PauseController

    public private(set) var lastImportError: String?
    /// Wired by the composition root when Sparkle is configured.
    public var checkForUpdates: (() -> Void)?

    public init(
        coordinator: WallpaperCoordinator,
        importPipeline: ImportPipeline,
        settings: AppSettings,
        pauseController: PauseController
    ) {
        self.coordinator = coordinator
        self.importPipeline = importPipeline
        self.settings = settings
        self.pauseController = pauseController
    }

    public var isManuallyPaused: Bool { pauseController.isManuallyPaused }

    public var activeWallpaperTitle: String? { coordinator.activeDescription }

    /// "Aurora Loop — paused (on battery)" when suspended, plain title otherwise.
    public func statusLine(for title: String) -> String {
        let reasons = pauseController.activeGlobalReasons
        guard !reasons.isEmpty else { return title }
        let labels: [GlobalPauseReason: String] = [
            .manual: "paused",
            .systemSleep: "sleeping",
            .screensAsleep: "displays asleep",
            .locked: "locked",
            .screensaver: "screensaver",
            .lowPower: "low power mode",
            .onBattery: "on battery",
        ]
        let why = reasons.compactMap { labels[$0] }.sorted().joined(separator: ", ")
        return "\(title) — paused (\(why))"
    }

    /// Import any supported URL and show it on every display.
    public func importAndApply(url: URL) {
        Task {
            do {
                let item = try await importPipeline.importURL(url)
                await coordinator.apply(item, to: .allDisplays)
                lastImportError = nil
            } catch {
                lastImportError = friendlyImportError(error, url: url)
                NSLog("GodlyPaper: import failed for \(url.lastPathComponent): \(error)")
                // The MenuBarExtra menu is closed by now; a SwiftUI .alert has
                // nowhere to attach.
                let alert = NSAlert()
                alert.messageText = "Import failed"
                alert.informativeText = lastImportError ?? ""
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
            }
        }
    }

    public func chooseVideo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Choose a video to use as your wallpaper"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importAndApply(url: url)
    }

    public func chooseWebWallpaper() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.html, .folder]
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Choose an HTML file or a folder containing index.html"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importAndApply(url: url)
    }

    public func togglePaused() {
        let paused = !pauseController.isManuallyPaused
        settings.manuallyPaused = paused
        pauseController.setSignal(.manual, active: paused)
    }

    public func clearWallpaper() {
        Task { await coordinator.clearAll() }
    }
}
