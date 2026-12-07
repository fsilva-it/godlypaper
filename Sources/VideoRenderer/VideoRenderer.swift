import AppKit
import AVFoundation
import GPCore
import WallpaperEngine

/// Hardware-accelerated looping video renderer: `AVQueuePlayer` +
/// `AVPlayerLooper` for gapless loops, presented through an `AVPlayerLayer`.
/// HEVC decodes on the media engine (~2% CPU on Apple Silicon).
@MainActor
public final class VideoRenderer: WallpaperRenderer {
    public let view: NSView
    public let events: AsyncStream<RendererEvent>

    private let container: PlayerContainerView
    private let eventContinuation: AsyncStream<RendererEvent>.Continuation
    private let watchdog = PlaybackWatchdog()
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var contentURL: URL?

    public init() {
        container = PlayerContainerView(frame: .zero)
        view = container
        (events, eventContinuation) = AsyncStream.makeStream(of: RendererEvent.self)
        watchdog.onRebuild = { [weak self] in self?.rebuildPlayerItem() }
        watchdog.onOutcome = { [weak self] outcome in
            switch outcome {
            case .healthy: break
            case .kicked, .rebuilt: self?.eventContinuation.yield(.stalled)
            case .unrecoverable: self?.eventContinuation.yield(.unrecoverable)
            }
        }
    }

    public func load(_ content: LoadedContent, context: RenderContext) async throws {
        let asset = AVURLAsset(url: content.url)
        guard try await asset.load(.isPlayable) else {
            eventContinuation.yield(.failed(message: "Asset is not playable"))
            throw VideoRendererError.notPlayable(content.url)
        }

        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 1

        let player = AVQueuePlayer()
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.automaticallyWaitsToMinimizeStalling = false

        self.player = player
        self.contentURL = content.url
        looper = AVPlayerLooper(player: player, templateItem: item)
        container.attach(player: player)
        watchdog.attach(player: player)
        eventContinuation.yield(.loaded)
    }

    public func apply(_ command: RendererCommand) {
        switch command {
        case .play:
            player?.play()
            watchdog.setExpectedPlaying(true)
        case .pause:
            player?.pause()
            watchdog.setExpectedPlaying(false)
        case .setFitMode(let mode):
            container.fitMode = mode
            container.playerLayer.videoGravity = Self.gravity(for: mode)
        case .setMuted(let muted):
            player?.isMuted = muted
        case .setVolume(let volume):
            player?.volume = Float(max(0, min(1, volume)))
        case .applyProperties:
            break // video wallpapers have no user properties (yet)
        case .reload:
            rebuildPlayerItem()
            player?.play()
            watchdog.setExpectedPlaying(true)
        case .healthCheck:
            watchdog.checkNow()
        }
    }

    /// Tier-2 recovery and explicit reload: fresh item + looper on the same
    /// player, from the original URL.
    private func rebuildPlayerItem() {
        guard let player, let contentURL else { return }
        looper?.disableLooping()
        player.removeAllItems()
        let item = AVPlayerItem(url: contentURL)
        item.preferredForwardBufferDuration = 1
        looper = AVPlayerLooper(player: player, templateItem: item)
    }

    public func resize(to size: CGSize, scaleFactor: CGFloat) {
        container.playerLayer.contentsScale = scaleFactor
        container.needsLayout = true
    }

    public func captureStill() async -> CGImage? {
        guard let asset = (player?.currentItem?.asset) else { return nil }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let time = player?.currentTime() ?? CMTime(seconds: 0.5, preferredTimescale: 600)
        return try? await generator.image(at: time).image
    }

    public func teardown() {
        watchdog.stop()
        looper?.disableLooping()
        looper = nil
        player?.pause()
        player?.removeAllItems()
        player = nil
        contentURL = nil
        container.detachPlayer()
        eventContinuation.finish()
    }

    static func gravity(for mode: FitMode) -> AVLayerVideoGravity {
        switch mode {
        case .fill: .resizeAspectFill
        case .fit: .resizeAspect
        case .stretch: .resize
        case .center: .resizeAspect
        }
    }
}

public enum VideoRendererError: Error {
    case notPlayable(URL)
}

/// Layer-backed host view keeping the `AVPlayerLayer` glued to its bounds —
/// except in `.center` mode, where the layer takes the video's natural size.
@MainActor
final class PlayerContainerView: NSView {
    let playerLayer = AVPlayerLayer()

    var fitMode: FitMode = .fill {
        didSet { needsLayout = true }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        playerLayer.videoGravity = .resizeAspectFill
        // Trilinear softens the shimmer of large realtime downscales
        // (4K sources on smaller panels); 1:1 content is unaffected.
        playerLayer.minificationFilter = .trilinear
        playerLayer.magnificationFilter = .linear
        layer?.addSublayer(playerLayer)
    }

    // Manually-added sublayers do NOT inherit the window's Retina backing
    // scale — without this the video renders at 1x and CA upscales it blurry.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncContentsScale()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        syncContentsScale()
    }

    private func syncContentsScale() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        if playerLayer.contentsScale != scale {
            playerLayer.contentsScale = scale
            needsLayout = true
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not supported") }

    func attach(player: AVPlayer) {
        playerLayer.player = player
        needsLayout = true
    }

    func detachPlayer() {
        playerLayer.player = nil
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = centeredFrame() ?? bounds
        CATransaction.commit()
    }

    /// `.center`: video at natural size, unscaled, centered — nil (full
    /// bounds) until the presentation size is known.
    private func centeredFrame() -> CGRect? {
        guard fitMode == .center,
              let size = playerLayer.player?.currentItem?.presentationSize,
              size != .zero
        else { return nil }
        let scale = playerLayer.contentsScale > 0 ? playerLayer.contentsScale : 1
        let points = CGSize(width: size.width / scale, height: size.height / scale)
        return CGRect(
            x: (bounds.width - points.width) / 2,
            y: (bounds.height - points.height) / 2,
            width: points.width,
            height: points.height
        )
    }
}
