import AppKit
import Foundation
import IOKit.ps

/// Translates system notifications into `PauseController` signals:
///
/// | signal | source |
/// |---|---|
/// | systemSleep    | NSWorkspace will/didSleep |
/// | screensAsleep  | NSWorkspace screensDidSleep/Wake |
/// | locked         | com.apple.screenIsLocked/Unlocked (distributed) |
/// | screensaver    | com.apple.screensaver.didstart/didstop (distributed) |
/// | lowPower       | ProcessInfo.isLowPowerModeEnabled |
/// | onBattery      | IOPSNotificationCreateRunLoopSource |
///
/// Also fires `onWake` (watchdog health check + occlusion re-poll hooks).
@MainActor
public final class SystemSignalMonitor {
    private unowned let pauseController: PauseController
    /// Invoked on system wake, screen unlock, and space changes — moments
    /// where players may have silently died and occlusion certainly changed.
    public var onWake: () -> Void = {}
    public var onSpaceChange: () -> Void = {}

    nonisolated(unsafe) private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    nonisolated(unsafe) private var powerSource: CFRunLoopSource?

    public init(pauseController: PauseController) {
        self.pauseController = pauseController
    }

    public func start() {
        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()

        observe(workspace, NSWorkspace.willSleepNotification) { $0.set(.systemSleep, true) }
        observe(workspace, NSWorkspace.didWakeNotification) {
            $0.set(.systemSleep, false)
            $0.wake()
        }
        observe(workspace, NSWorkspace.screensDidSleepNotification) { $0.set(.screensAsleep, true) }
        observe(workspace, NSWorkspace.screensDidWakeNotification) {
            $0.set(.screensAsleep, false)
            $0.wake()
        }
        observe(workspace, NSWorkspace.activeSpaceDidChangeNotification) { $0.spaceChange() }
        observe(distributed, .init("com.apple.screenIsLocked")) { $0.set(.locked, true) }
        observe(distributed, .init("com.apple.screenIsUnlocked")) {
            $0.set(.locked, false)
            $0.wake()
        }
        observe(distributed, .init("com.apple.screensaver.didstart")) { $0.set(.screensaver, true) }
        observe(distributed, .init("com.apple.screensaver.didstop")) { $0.set(.screensaver, false) }
        observe(NotificationCenter.default, .NSProcessInfoPowerStateDidChange) { $0.refreshLowPower() }

        refreshLowPower()
        startBatteryMonitoring()
    }

    public func stop() {
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        if let powerSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .defaultMode)
            self.powerSource = nil
        }
    }

    deinit {
        for (center, token) in observers { center.removeObserver(token) }
        if let powerSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .defaultMode)
        }
    }

    // MARK: - Internals

    private func observe(
        _ center: NotificationCenter,
        _ name: Notification.Name,
        handler: @escaping @MainActor (SystemSignalMonitor) -> Void
    ) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                handler(self)
            }
        }
        observers.append((center, token))
    }

    private func set(_ reason: GlobalPauseReason, _ active: Bool) {
        pauseController.setSignal(reason, active: active)
    }

    private func wake() { onWake() }
    private func spaceChange() { onSpaceChange() }

    private func refreshLowPower() {
        pauseController.setSignal(.lowPower, active: ProcessInfo.processInfo.isLowPowerModeEnabled)
    }

    func refreshBattery() {
        let onBattery = (IOPSGetProvidingPowerSourceType(nil)?.takeRetainedValue() as String?)
            == kIOPMBatteryPowerKey
        pauseController.setSignal(.onBattery, active: onBattery)
    }

    private func startBatteryMonitoring() {
        refreshBattery()
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<SystemSignalMonitor>.fromOpaque(context).takeUnretainedValue()
            // The source is scheduled on the main run loop, so this is main.
            MainActor.assumeIsolated { monitor.refreshBattery() }
        }, context)?.takeRetainedValue() else { return }
        powerSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
    }
}
