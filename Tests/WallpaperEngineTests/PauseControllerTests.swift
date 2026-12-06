import CoreGraphics
import GPCore
import Testing
@testable import WallpaperEngine

/// Synchronous harness: the injected scheduler runs debounced work
/// immediately, and verdicts are recorded per display.
@MainActor
private func makeController() -> (PauseController, Verdicts) {
    let verdicts = Verdicts()
    let controller = PauseController(schedule: { _, work in work.perform() })
    controller.applyVerdict = { display, shouldPlay in
        verdicts.record(display, shouldPlay)
    }
    return (controller, verdicts)
}

@MainActor
private final class Verdicts {
    private(set) var log: [(CGDirectDisplayID, Bool)] = []
    func record(_ display: CGDirectDisplayID, _ shouldPlay: Bool) {
        log.append((display, shouldPlay))
    }
    var last: [CGDirectDisplayID: Bool] {
        var result: [CGDirectDisplayID: Bool] = [:]
        for (display, verdict) in log { result[display] = verdict }
        return result
    }
}

@MainActor
@Suite struct PauseControllerTests {
    @Test func playsByDefault() {
        let (controller, _) = makeController()
        controller.setKnownDisplays([1])
        #expect(controller.shouldPlay(display: 1))
    }

    @Test func globalSignalPausesEveryDisplay() {
        let (controller, verdicts) = makeController()
        controller.setKnownDisplays([1, 2])
        controller.setSignal(.systemSleep, active: true)
        #expect(verdicts.last[1] == false)
        #expect(verdicts.last[2] == false)
        controller.setSignal(.systemSleep, active: false)
        #expect(verdicts.last[1] == true)
        #expect(verdicts.last[2] == true)
    }

    @Test func occlusionPausesOnlyThatDisplay() {
        let (controller, verdicts) = makeController()
        controller.setKnownDisplays([1, 2])
        controller.setOccluded(1, true)
        #expect(verdicts.last[1] == false)
        #expect(verdicts.last[2] != false)
        #expect(!controller.shouldPlay(display: 1))
        #expect(controller.shouldPlay(display: 2))
    }

    @Test func verdictOnlyEmittedOnChange() {
        let (controller, verdicts) = makeController()
        controller.setKnownDisplays([1])
        // Baseline: the initial verdict for a newly-known display.
        let baseline = verdicts.log.count
        controller.setSignal(.locked, active: true)
        controller.setSignal(.screensaver, active: true)
        let countAfterTwoPauses = verdicts.log.count
        // Second reason must not re-emit a pause verdict.
        #expect(countAfterTwoPauses == baseline + 1)
        controller.setSignal(.locked, active: false)
        // Screensaver still active — still paused, no verdict change.
        #expect(verdicts.log.count == countAfterTwoPauses)
        controller.setSignal(.screensaver, active: false)
        #expect(verdicts.last[1] == true)
    }

    @Test func batteryPolicyKeepPlayingIgnoresBatterySignals() {
        let (controller, _) = makeController()
        controller.policy = .init(battery: .keepPlaying, pauseWhenCovered: true)
        controller.setKnownDisplays([1])
        controller.setSignal(.onBattery, active: true)
        controller.setSignal(.lowPower, active: true)
        #expect(controller.shouldPlay(display: 1))
    }

    @Test func batteryPolicyLowPowerOnlyAdmitsLowPowerNotBattery() {
        let (controller, _) = makeController()
        controller.policy = .init(battery: .pauseOnLowPowerOnly, pauseWhenCovered: true)
        controller.setKnownDisplays([1])
        controller.setSignal(.onBattery, active: true)
        #expect(controller.shouldPlay(display: 1))
        controller.setSignal(.lowPower, active: true)
        #expect(!controller.shouldPlay(display: 1))
    }

    @Test func batteryPolicyPauseOnBatteryAdmitsBoth() {
        let (controller, _) = makeController()
        controller.policy = .init(battery: .pauseOnBattery, pauseWhenCovered: true)
        controller.setKnownDisplays([1])
        controller.setSignal(.onBattery, active: true)
        #expect(!controller.shouldPlay(display: 1))
    }

    @Test func pauseWhenCoveredOffIgnoresOcclusion() {
        let (controller, _) = makeController()
        controller.policy = .init(battery: .pauseOnLowPowerOnly, pauseWhenCovered: false)
        controller.setKnownDisplays([1])
        controller.setOccluded(1, true)
        #expect(controller.shouldPlay(display: 1))
    }

    @Test func policyChangeRecomputesVerdicts() {
        let (controller, verdicts) = makeController()
        controller.setKnownDisplays([1])
        controller.setSignal(.onBattery, active: true)
        #expect(controller.shouldPlay(display: 1))
        controller.policy = .init(battery: .pauseOnBattery, pauseWhenCovered: true)
        #expect(verdicts.last[1] == false)
    }

    @Test func removedDisplayDropsItsOcclusion() {
        let (controller, _) = makeController()
        controller.setKnownDisplays([1, 2])
        controller.setOccluded(2, true)
        controller.setKnownDisplays([1])
        // Display 2 replugged later starts clean.
        controller.setKnownDisplays([1, 2])
        #expect(controller.shouldPlay(display: 2))
    }

    @Test func manualPauseSurvivesOtherSignalChurn() {
        let (controller, _) = makeController()
        controller.setKnownDisplays([1])
        controller.setSignal(.manual, active: true)
        controller.setSignal(.systemSleep, active: true)
        controller.setSignal(.systemSleep, active: false)
        #expect(!controller.shouldPlay(display: 1))
        #expect(controller.isManuallyPaused)
    }
}
