import AppKit
import GPCore
import WallpaperEngine
import WebKit

/// Web/HTML wallpaper renderer: a `WKWebView` (whose content already runs in
/// WebKit's own process) plus the Wallpaper Engine web API shim, injected at
/// document start. Pause = shim `setPaused(true)` + `pauseAllMediaPlayback`
/// + hiding the view (WebKit throttles rAF for hidden views → near-zero CPU).
@MainActor
public final class WebRenderer: NSObject, WallpaperRenderer {
    public var view: NSView { webView }
    public let events: AsyncStream<RendererEvent>

    private let eventContinuation: AsyncStream<RendererEvent>.Continuation
    private var webView: WKWebView!
    private var contentFolder: URL?
    private var entryURL: URL?
    private var project: WEProject?
    private var initialProperties: [String: WEPropertyValue]?
    private var pendingLoad: CheckedContinuation<Void, Error>?

    override public init() {
        (events, eventContinuation) = AsyncStream.makeStream(of: RendererEvent.self)
        super.init()

        let configuration = WKWebViewConfiguration()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.allowsAirPlayForMediaPlayback = false

        let controller = WKUserContentController()
        if let shim = Self.shimSource() {
            controller.addUserScript(WKUserScript(
                source: shim,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            ))
        }
        controller.add(ShimMessageHandler { [weak self] type, body in
            self?.handleShimMessage(type: type, body: body)
        }, name: "godlypaper")
        configuration.userContentController = controller

        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        Self.setTransparentBackground(webView)
    }

    // MARK: - WallpaperRenderer

    public func load(_ content: LoadedContent, context: RenderContext) async throws {
        let entry: URL
        let folder: URL
        var isDirectory: ObjCBool = false
        FileManager.default.fileExists(atPath: content.url.path, isDirectory: &isDirectory)
        if isDirectory.boolValue {
            folder = content.url
            entry = content.url.appendingPathComponent("index.html")
        } else {
            folder = content.url.deletingLastPathComponent()
            entry = content.url
        }
        guard FileManager.default.fileExists(atPath: entry.path) else {
            throw WebRendererError.entryNotFound(entry)
        }
        contentFolder = folder
        entryURL = entry
        initialProperties = content.properties
        // Fallback for raw WE folders: a sibling project.json provides defaults.
        if initialProperties == nil {
            project = try? WEProject.parse(fileURL: folder.appendingPathComponent("project.json"))
        }

        webView.loadFileURL(entry, allowingReadAccessTo: folder)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            pendingLoad = continuation
        }
        deliverInitialProperties()
        eventContinuation.yield(.loaded)
    }

    public func apply(_ command: RendererCommand) {
        switch command {
        case .play:
            webView.isHidden = false
            dispatch("setPaused", payload: false)
            resumeMedia()
        case .pause:
            dispatch("setPaused", payload: true)
            webView.pauseAllMediaPlayback()
            webView.isHidden = true
        case .setFitMode:
            break // web content always fills its view
        case .setMuted(let muted):
            dispatch("setMuted", payload: muted)
        case .setVolume:
            break
        case .applyProperties(let values):
            deliverProperties(values)
        case .reload:
            webView.reload()
        case .healthCheck:
            healthCheck()
        }
    }

    public func resize(to size: CGSize, scaleFactor: CGFloat) {
        webView.needsLayout = true
    }

    public func captureStill() async -> CGImage? {
        let configuration = WKSnapshotConfiguration()
        guard let image = try? await webView.takeSnapshot(configuration: configuration) else {
            return nil
        }
        var rect = CGRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    public func teardown() {
        pendingLoad?.resume(throwing: WebRendererError.tornDown)
        pendingLoad = nil
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "godlypaper")
        eventContinuation.finish()
    }

    // MARK: - Internals

    private func deliverInitialProperties() {
        if let initialProperties {
            deliverProperties(initialProperties)
        } else if let project {
            deliverProperties(project.defaultPropertyValues)
        }
    }

    /// WE shape: `{key: {value: <primitive>}}`, delivered as deltas.
    private func deliverProperties(_ values: [String: WEPropertyValue]) {
        guard !values.isEmpty else { return }
        let payload = values.mapValues { ["value": $0.jsonObject] }
        dispatch("applyUserProperties", payloadObject: payload)
    }

    private func dispatch(_ event: String, payload: Bool) {
        evaluate("window.__godlypaper && window.__godlypaper.dispatch('\(event)', \(payload))")
    }

    private func dispatch(_ event: String, payloadObject: Any) {
        guard JSONSerialization.isValidJSONObject(payloadObject),
              let data = try? JSONSerialization.data(withJSONObject: payloadObject),
              let json = String(data: data, encoding: .utf8)
        else { return }
        evaluate("window.__godlypaper && window.__godlypaper.dispatch('\(event)', \(json))")
    }

    private func evaluate(_ script: String) {
        webView.evaluateJavaScript(script) { _, _ in }
    }

    private func resumeMedia() {
        evaluate("""
        (function(){var m=document.querySelectorAll('video,audio');\
        for(var i=0;i<m.length;i++){if(m[i].autoplay||!m[i].paused===false){m[i].play().catch(function(){});}}})()
        """)
    }

    private func healthCheck() {
        webView.evaluateJavaScript("1+1") { [weak self] result, _ in
            if (result as? Int) != 2 {
                // Page unresponsive (post-wake WebContent death) → reload.
                self?.webView.reload()
                self?.eventContinuation.yield(.stalled)
            }
        }
    }

    private func handleShimMessage(type: String, body: [String: Any]) {
        switch type {
        case "log":
            let level = body["level"] as? String ?? "info"
            let message = body["message"] as? String ?? ""
            eventContinuation.yield(.log(level: level, message: message))
        default:
            // shimReady / audioListenerRegistered — cheap liveness markers.
            eventContinuation.yield(.log(level: "debug", message: "shim: \(type)"))
        }
    }

    private static func shimSource() -> String? {
        guard let url = Bundle.module.url(forResource: "we-shim", withExtension: "js") else {
            assertionFailure("we-shim.js missing from bundle")
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// `drawsBackground` is a private-but-stable KVC key (used by Plash).
    /// Feature-tested so a future WebKit change degrades to a black
    /// background instead of crashing.
    private static func setTransparentBackground(_ webView: WKWebView) {
        guard webView.responds(to: NSSelectorFromString("_setDrawsBackground:")) ||
              webView.value(forKey: "drawsBackground") != nil
        else { return }
        webView.setValue(false, forKey: "drawsBackground")
    }
}

public enum WebRendererError: Error {
    case entryNotFound(URL)
    case navigationFailed(String)
    case tornDown
}

// MARK: - WKNavigationDelegate

extension WebRenderer: WKNavigationDelegate {
    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pendingLoad?.resume()
        pendingLoad = nil
    }

    public func webView(
        _ webView: WKWebView,
        didFail navigation: WKNavigation!,
        withError error: Error
    ) {
        pendingLoad?.resume(throwing: WebRendererError.navigationFailed(error.localizedDescription))
        pendingLoad = nil
    }

    public func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        pendingLoad?.resume(throwing: WebRendererError.navigationFailed(error.localizedDescription))
        pendingLoad = nil
    }

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        // Local wallpapers stay local: only file:/about: navigations allowed.
        // (Per-wallpaper `web.allowNetwork` opt-in arrives with manifests, M4.)
        let scheme = navigationAction.request.url?.scheme?.lowercased()
        decisionHandler(scheme == nil || scheme == "file" || scheme == "about" ? .allow : .cancel)
    }
}

/// Weak-forwarding message handler (WKUserContentController retains handlers;
/// this avoids a retain cycle through the renderer).
private final class ShimMessageHandler: NSObject, WKScriptMessageHandler {
    private let onMessage: @MainActor (String, [String: Any]) -> Void

    init(onMessage: @escaping @MainActor (String, [String: Any]) -> Void) {
        self.onMessage = onMessage
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard let dict = message.body as? [String: Any],
              let type = dict["type"] as? String
        else { return }
        let body = dict["body"] as? [String: Any] ?? [:]
        MainActor.assumeIsolated { onMessage(type, body) }
    }
}
