import CoreGraphics
import Foundation
import GPCore

/// Why playback is globally suspended. `manual` comes from the menu bar and
/// survives relaunch; the rest are system signals owned by
/// `SystemSignalMonitor`.
public enum GlobalPauseReason: String, Hashable, Sendable, CaseIterable, Codable {
    case manual
    case systemSleep
    case screensAsleep
    case locked
    case screensaver
    case lowPower
    case onBattery
}

/// Why one display's playback is suspended.
public enum DisplayPauseReason: String, Hashable, Sendable, Codable {
    case occluded
}

/// Pure pause state. Playback on a display happens iff no global reason and
/// no per-display reason is active.
public struct PauseState: Equatable, Sendable {
    public var global: Set<GlobalPauseReason> = []
    public var perDisplay: [CGDirectDisplayID: Set<DisplayPauseReason>] = [:]

    public func shouldPlay(display: CGDirectDisplayID) -> Bool {
        global.isEmpty && (perDisplay[display] ?? []).isEmpty
    }
}

/// Single authority over play/pause. Raw system facts come in via
/// `setSignal`/`setOccluded`; policy (battery admission, covered-pause opt-out)
/// filters them into `PauseState`; verdict *changes* per display are emitted
/// through `applyVerdict` after a debounce that coalesces signal bursts
/// (Mission Control flapping, wake storms).
@MainActor
public final class PauseController {
    public struct Policy: Equatable, Sendable {
        public var battery: BatteryPolicy
        public var pauseWhenCovered: Bool

        public init(battery: BatteryPolicy = .pauseOnLowPowerOnly, pauseWhenCovered: Bool = true) {
            self.battery = battery
            self.pauseWhenCovered = pauseWhenCovered
        }
    }

    /// Called with (displayID, shouldPlay) whenever a display's verdict flips.
    public var applyVerdict: (CGDirectDisplayID, Bool) -> Void = { _, _ in }

    private(set) public var state = PauseState()
    public var policy = Policy() {
        didSet { if policy != oldValue { recompute() } }
    }

    // Raw facts, pre-policy.
    private var rawSignals: Set<GlobalPauseReason> = []
    private var rawOccluded: Set<CGDirectDisplayID> = []
    private var knownDisplays: Set<CGDirectDisplayID> = []
    private var issuedVerdicts: [CGDirectDisplayID: Bool] = [:]

    private var debounceWork: DispatchWorkItem?
    private let debounceInterval: TimeInterval
    /// Injectable scheduler so tests run synchronously.
    private let schedule: (TimeInterval, DispatchWorkItem) -> Void

    public init(
        debounceInterval: TimeInterval = 0.25,
        schedule: ((TimeInterval, DispatchWorkItem) -> Void)? = nil
    ) {
        self.debounceInterval = debounceInterval
        self.schedule = schedule ?? { delay, work in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    // MARK: - Inputs

    public func setSignal(_ reason: GlobalPauseReason, active: Bool) {
        if active { rawSignals.insert(reason) } else { rawSignals.remove(reason) }
        recompute()
    }

    public func setOccluded(_ displayID: CGDirectDisplayID, _ occluded: Bool) {
        if occluded { rawOccluded.insert(displayID) } else { rawOccluded.remove(displayID) }
        recompute()
    }

    /// Keeps verdict bookkeeping in sync with attached displays.
    public func setKnownDisplays(_ displays: Set<CGDirectDisplayID>) {
        knownDisplays = displays
        rawOccluded.formIntersection(displays)
        issuedVerdicts = issuedVerdicts.filter { displays.contains($0.key) }
        recompute()
    }

    /// Verdict a freshly-built surface should start with (no debounce).
    public func shouldPlay(display: CGDirectDisplayID) -> Bool {
        computeState().shouldPlay(display: display)
    }

    public var activeGlobalReasons: Set<GlobalPauseReason> { state.global }
    public var isManuallyPaused: Bool { rawSignals.contains(.manual) }

    // MARK: - Reducer

    private func computeState() -> PauseState {
        var global = rawSignals
        switch policy.battery {
        case .keepPlaying:
            global.remove(.lowPower)
            global.remove(.onBattery)
        case .pauseOnLowPowerOnly:
            global.remove(.onBattery)
        case .pauseOnBattery:
            break
        }
        var perDisplay: [CGDirectDisplayID: Set<DisplayPauseReason>] = [:]
        if policy.pauseWhenCovered {
            for id in rawOccluded { perDisplay[id] = [.occluded] }
        }
        return PauseState(global: global, perDisplay: perDisplay)
    }

    private func recompute() {
        debounceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            MainActor.assumeIsolated { self.commit() }
        }
        debounceWork = work
        schedule(debounceInterval, work)
    }

    private func commit() {
        state = computeState()
        for display in knownDisplays {
            let verdict = state.shouldPlay(display: display)
            if issuedVerdicts[display] != verdict {
                issuedVerdicts[display] = verdict
                applyVerdict(display, verdict)
            }
        }
    }
}
