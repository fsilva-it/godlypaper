import Foundation
import Observation

/// User-facing settings, backed by `UserDefaults` (injectable for tests).
/// Grows with the milestones; M1 only needs the last applied wallpaper.
@MainActor
@Observable
public final class AppSettings {
    private let defaults: UserDefaults

    private enum Key {
        static let manuallyPaused = "manuallyPaused"
        static let batteryPolicy = "batteryPolicy"
        static let pauseWhenCovered = "pauseWhenCovered"
        static let setSystemStillFrame = "setSystemStillFrame"
        static let galleryIndexURL = "galleryIndexURL"
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.manuallyPaused = defaults.bool(forKey: Key.manuallyPaused)
        self.batteryPolicy = defaults.string(forKey: Key.batteryPolicy)
            .flatMap(BatteryPolicy.init(rawValue:)) ?? .pauseOnLowPowerOnly
        self.pauseWhenCovered = defaults.object(forKey: Key.pauseWhenCovered) as? Bool ?? true
        self.setSystemStillFrame = defaults.object(forKey: Key.setSystemStillFrame) as? Bool ?? true
        self.galleryIndexURL = defaults.string(forKey: Key.galleryIndexURL)
    }

    /// Manual pause from the menu bar; survives relaunch.
    public var manuallyPaused: Bool {
        didSet { defaults.set(manuallyPaused, forKey: Key.manuallyPaused) }
    }

    public var batteryPolicy: BatteryPolicy {
        didSet { defaults.set(batteryPolicy.rawValue, forKey: Key.batteryPolicy) }
    }

    /// Pause a display's playback when its wallpaper is covered by windows.
    public var pauseWhenCovered: Bool {
        didSet { defaults.set(pauseWhenCovered, forKey: Key.pauseWhenCovered) }
    }

    /// Mirror a still frame to the system wallpaper so Mission Control and
    /// the lock screen match the live wallpaper.
    public var setSystemStillFrame: Bool {
        didSet { defaults.set(setSystemStillFrame, forKey: Key.setSystemStillFrame) }
    }

    /// Override for the gallery index URL (self-hosted galleries, testing).
    /// nil = the official index.
    public var galleryIndexURL: String? {
        didSet { defaults.set(galleryIndexURL, forKey: Key.galleryIndexURL) }
    }
}
