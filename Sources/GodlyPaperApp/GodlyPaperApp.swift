import AppKit
import GPCore
import GalleryKit
import GodlyPaperUI
import LibraryKit
import Sparkle
import SwiftUI
import VideoRenderer
import WallpaperEngine
import WebRenderer

@main
struct GodlyPaperApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra("GodlyPaper", systemImage: "sparkles.tv") {
            MenuBarContentView(model: delegate.environment.menuModel)
        }
        Window("GodlyPaper", id: "library") {
            LibraryWindowView()
                .environment(delegate.environment.library)
                .environment(delegate.environment.assignments)
                .environment(delegate.environment.coordinator)
                .environment(delegate.environment.settings)
                .environment(delegate.environment.pipelineBox)
                .environment(delegate.environment.pauseBox)
                .environment(delegate.environment.gallery)
        }
        .defaultSize(width: 900, height: 560)
    }
}

/// Composition root. Builds the engine, library, gallery, pause governance,
/// occlusion detection and system signals; wires them together; keeps the app
/// a Dock-less menu-bar agent.
@MainActor
final class AppEnvironment {
    let settings: AppSettings
    let registry: RendererRegistry
    let windowManager: DesktopWindowManager
    let pauseController: PauseController
    let signalMonitor: SystemSignalMonitor
    let occlusionDetector: OcclusionDetector
    let stillMitigator: StillFrameMitigator
    let library: LibraryStore
    let assignments: AssignmentStore
    let coordinator: WallpaperCoordinator
    let pipelineBox: ImportPipelineBox
    let pauseBox: PauseControllerBox
    let gallery: GalleryClient
    /// Present only in bundled builds carrying SUFeedURL (+ public key);
    /// `swift run` and unconfigured builds simply hide the update UI.
    let updater: SPUStandardUpdaterController?
    let menuModel: MenuBarModel

    init() {
        settings = AppSettings()
        registry = RendererRegistry()
        registry.register(.video) { VideoRenderer() }
        registry.register(.web) { WebRenderer() }
        windowManager = DesktopWindowManager(registry: registry)
        pauseController = PauseController()
        signalMonitor = SystemSignalMonitor(pauseController: pauseController)
        occlusionDetector = OcclusionDetector(pauseController: pauseController)
        stillMitigator = StillFrameMitigator()
        library = LibraryStore()
        assignments = AssignmentStore()
        coordinator = WallpaperCoordinator(
            library: library,
            assignments: assignments,
            windowManager: windowManager
        )
        let pipeline = ImportPipeline(store: library)
        pipelineBox = ImportPipelineBox(pipeline)
        let indexURL = settings.galleryIndexURL.flatMap(URL.init(string:))
            ?? GalleryClient.defaultIndexURL
        gallery = GalleryClient(indexURL: indexURL)
        pauseBox = PauseControllerBox(pauseController)
        if Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil,
           Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil {
            updater = SPUStandardUpdaterController(
                startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        } else {
            updater = nil
        }
        menuModel = MenuBarModel(
            coordinator: coordinator,
            importPipeline: pipeline,
            settings: settings,
            pauseController: pauseController
        )

        pauseController.policy = .init(
            battery: settings.batteryPolicy,
            pauseWhenCovered: settings.pauseWhenCovered
        )
        pauseController.applyVerdict = { [weak self] displayID, shouldPlay in
            self?.windowManager.apply(shouldPlay ? .play : .pause, to: displayID)
        }
        windowManager.shouldStartPaused = { [weak self] displayID in
            self?.pauseController.shouldPlay(display: displayID) == false
        }
        windowManager.onSurfacesChanged = { [weak self] windows in
            guard let self else { return }
            pauseController.setKnownDisplays(Set(windows.keys))
            occlusionDetector.watch(windows: windows)
            if settings.setSystemStillFrame {
                if !windows.isEmpty {
                    let sources = windowManager.stillSources
                    Task {
                        // Let web wallpapers settle before capturing.
                        try? await Task.sleep(for: .seconds(2))
                        await self.stillMitigator.updateStills(for: sources)
                    }
                } else if !windowManager.hasActiveWallpaper {
                    // Explicit "Clear Wallpaper": hand the desktop back.
                    stillMitigator.restoreOriginals()
                }
            }
        }
        signalMonitor.onWake = { [weak self] in
            self?.windowManager.applyToAll(.healthCheck)
            self?.occlusionDetector.pollNow()
        }
        signalMonitor.onSpaceChange = { [weak self] in
            self?.occlusionDetector.pollNow()
        }
        if let updater {
            menuModel.checkForUpdates = { updater.checkForUpdates(nil) }
        }
        if settings.manuallyPaused {
            pauseController.setSignal(.manual, active: true)
        }
        signalMonitor.start()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let environment = AppEnvironment()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu-bar agent: no Dock icon, no app switcher entry. LSUIElement in
        // Info.plist covers bundled launches; this covers `swift run`.
        NSApp.setActivationPolicy(.accessory)

        let cliArgument = Self.wallpaperArgument()
        Task {
            await environment.coordinator.start()
            if let path = cliArgument {
                environment.menuModel.importAndApply(url: URL(fileURLWithPath: path))
            }
            // Warm the gallery in the background so the tab opens current.
            await environment.gallery.refresh()
        }
    }

    /// Dev/testing hook (precursor of the Phase-3 CLI): `--wallpaper <path>`
    /// imports and applies without touching the UI. (`--video`/`--web` remain
    /// as aliases.)
    private static func wallpaperArgument() -> String? {
        let arguments = CommandLine.arguments
        for flag in ["--wallpaper", "--video", "--web"] {
            if let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) {
                return arguments[index + 1]
            }
        }
        return nil
    }
}
