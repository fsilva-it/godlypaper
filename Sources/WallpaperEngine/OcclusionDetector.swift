import AppKit
import CoreGraphics

/// Per-display "is the wallpaper actually visible?" detection, feeding
/// `PauseController.setOccluded`. Two independent signals, because each is
/// unreliable alone:
///
/// 1. `NSWindow.occlusionState` — free and instant, but only flips when the
///    window is ~100% covered.
/// 2. A 2s geometric poll of `CGWindowListCopyWindowInfo`: normal-layer,
///    near-opaque windows of other apps are unioned and compared against each
///    display's visible frame; coverage ≥ 0.98 counts as occluded. This is
///    also the fullscreen-app detector.
///
/// Either signal sets `.occluded`; both must clear it.
@MainActor
public final class OcclusionDetector {
    private unowned let pauseController: PauseController
    /// Coverage of a display's visibleFrame at/above which it counts occluded.
    private let threshold: Double
    private var timer: Timer?
    nonisolated(unsafe) private var windowObservers: [NSObjectProtocol] = []

    /// Latest per-signal verdicts, merged before reporting.
    private var byOcclusionState: [CGDirectDisplayID: Bool] = [:]
    private var byCoverage: [CGDirectDisplayID: Bool] = [:]

    /// Windows being watched, per display.
    private var watched: [CGDirectDisplayID: NSWindow] = [:]

    public init(pauseController: PauseController, threshold: Double = 0.98) {
        self.pauseController = pauseController
        self.threshold = threshold
    }

    /// Called by the engine whenever surfaces change.
    public func watch(windows: [CGDirectDisplayID: NSWindow]) {
        for token in windowObservers { NotificationCenter.default.removeObserver(token) }
        windowObservers.removeAll()
        watched = windows
        byOcclusionState = byOcclusionState.filter { windows.keys.contains($0.key) }
        byCoverage = byCoverage.filter { windows.keys.contains($0.key) }

        for (displayID, window) in windows {
            let token = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification,
                object: window,
                queue: .main
            ) { [weak self, weak window] _ in
                MainActor.assumeIsolated {
                    guard let self, let window else { return }
                    // Read live state instead of trusting the notification —
                    // a missed notification then self-corrects.
                    self.byOcclusionState[displayID] = !window.occlusionState.contains(.visible)
                    self.report(displayID)
                }
            }
            windowObservers.append(token)
        }
        if windows.isEmpty {
            stopPolling()
        } else {
            startPolling()
            pollNow()
        }
    }

    public func pollNow() {
        guard !watched.isEmpty else { return }
        let covered = Self.coveredDisplays(
            ownPID: ProcessInfo.processInfo.processIdentifier,
            threshold: threshold
        )
        for displayID in watched.keys {
            byCoverage[displayID] = covered.contains(displayID)
            // Refresh signal 1 opportunistically as well.
            if let window = watched[displayID] {
                byOcclusionState[displayID] = !window.occlusionState.contains(.visible)
            }
            report(displayID)
        }
    }

    public func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    deinit {
        for token in windowObservers { NotificationCenter.default.removeObserver(token) }
    }

    // MARK: - Internals

    private func startPolling() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollNow() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func report(_ displayID: CGDirectDisplayID) {
        let occluded = (byOcclusionState[displayID] ?? false) || (byCoverage[displayID] ?? false)
        pauseController.setOccluded(displayID, occluded)
    }

    /// Displays whose visible frame is covered ≥ `threshold` by other apps'
    /// normal-layer, near-opaque windows. Pure given the window list; exposed
    /// internally for testability of the plumbing around it.
    static func coveredDisplays(ownPID: Int32, threshold: Double) -> Set<CGDirectDisplayID> {
        guard let info = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return [] }

        // CGWindowList coordinates are global top-left-origin; NSScreen frames
        // are bottom-left-origin. Flip using the primary screen's height.
        guard let primary = NSScreen.screens.first else { return [] }
        let primaryMaxY = primary.frame.maxY

        let coveringRects: [CGRect] = info.compactMap { entry in
            guard
                let layer = entry[kCGWindowLayer as String] as? Int, layer == 0,
                let alpha = entry[kCGWindowAlpha as String] as? Double, alpha > 0.95,
                let pid = entry[kCGWindowOwnerPID as String] as? Int32, pid != ownPID,
                let boundsDict = entry[kCGWindowBounds as String] as? [String: Any],
                let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary)
            else { return nil }
            return bounds
        }

        var covered: Set<CGDirectDisplayID> = []
        for screen in NSScreen.screens {
            guard let displayID = screen.displayID else { continue }
            let vf = screen.visibleFrame
            let target = CGRect(
                x: vf.origin.x,
                y: primaryMaxY - vf.maxY,
                width: vf.width,
                height: vf.height
            )
            if CoverageMath.coverage(of: coveringRects, over: target) >= threshold {
                covered.insert(displayID)
            }
        }
        return covered
    }
}
