import AVFoundation
import Foundation

/// AVPlayer can silently freeze after long uptimes and sleep cycles (the #1
/// complaint across this app category). While playback is expected, sample
/// `currentTime()` every 5s; identical consecutive samples escalate through
/// recovery tiers:
///
///   1. seek to current time + play (cheap kick)
///   2. caller rebuilds the player item (`onRebuild`)
///   3. give up and report `.unrecoverable` (engine reloads the renderer)
@MainActor
final class PlaybackWatchdog {
    enum Outcome { case healthy, kicked, rebuilt, unrecoverable }

    var onOutcome: (Outcome) -> Void = { _ in }
    /// Tier-2 recovery, provided by the renderer (rebuild item + looper).
    var onRebuild: () -> Void = {}

    private weak var player: AVQueuePlayer?
    private var timer: Timer?
    private var lastSample: CMTime?
    private var strikes = 0
    private var expectedPlaying = false

    func attach(player: AVQueuePlayer) {
        self.player = player
        lastSample = nil
        strikes = 0
    }

    func setExpectedPlaying(_ playing: Bool) {
        expectedPlaying = playing
        lastSample = nil
        strikes = 0
        if playing { start() } else { stop() }
    }

    /// Immediate check, forced by the engine after wake/unlock.
    func checkNow() {
        guard expectedPlaying, let player else { return }
        let current = player.currentTime()
        defer { lastSample = current }
        guard let last = lastSample else { return }

        if current != last, player.rate > 0 {
            if strikes > 0 {
                strikes = 0
                onOutcome(.healthy)
            }
            return
        }

        strikes += 1
        switch strikes {
        case 1:
            player.seek(to: current)
            player.play()
            onOutcome(.kicked)
        case 2:
            onRebuild()
            player.play()
            onOutcome(.rebuilt)
        default:
            stop()
            onOutcome(.unrecoverable)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 5.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkNow() }
        }
        timer.tolerance = 1.0
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
