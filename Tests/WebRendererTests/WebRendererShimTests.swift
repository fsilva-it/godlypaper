import Foundation
import GPCore
import Testing
import WallpaperEngine
import WebKit
@testable import WebRenderer

/// End-to-end shim probe: a real offscreen WKWebView loads a page that
/// records everything the shim delivers, then we read the page state back.
@MainActor
@Suite(.serialized) struct WebRendererShimTests {
    static let probeHTML = """
    <!DOCTYPE html><html><head><meta charset="utf-8"></head><body>
    <script>
    window.__received = { props: [], paused: null, general: [] };
    window.wallpaperPropertyListener = {
        applyUserProperties: function (p) { window.__received.props.push(p); },
        applyGeneralProperties: function (p) { window.__received.general.push(p); },
        setPaused: function (v) { window.__received.paused = v; }
    };
    window.wallpaperRegisterAudioListener(function () {});
    </script>
    </body></html>
    """

    private func makeFixture() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gp-shim-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Self.probeHTML.write(
            to: dir.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        let project = """
        {"title":"Probe","type":"web","file":"index.html","general":{"properties":{
          "speed":{"type":"slider","value":2.5},
          "tint":{"type":"color","value":"0.1 0.2 0.3"}
        }}}
        """
        try project.write(
            to: dir.appendingPathComponent("project.json"), atomically: true, encoding: .utf8)
        return dir
    }

    private func evaluate(_ renderer: WebRenderer, _ script: String) async throws -> Any? {
        let webView = try #require(renderer.view as? WKWebView)
        return try await webView.evaluateJavaScript(script)
    }

    @Test func shimDeliversDefaultsPauseAndDeltas() async throws {
        let dir = try makeFixture()
        defer { try? FileManager.default.removeItem(at: dir) }

        let renderer = WebRenderer()
        let context = RenderContext(displayID: 1, size: .init(width: 640, height: 400), scale: 2, initiallyPaused: false)
        try await renderer.load(LoadedContent(type: .web, url: dir), context: context)

        // Initial defaults from project.json arrive as one full set.
        try await pumpUntil(renderer, "window.__received.props.length >= 1")
        let firstProps = try await json(renderer, "window.__received.props[0]")
        #expect((firstProps["speed"] as? [String: Any])?["value"] as? Double == 2.5)
        #expect((firstProps["tint"] as? [String: Any])?["value"] as? String == "0.1 0.2 0.3")

        // Pause / play reach setPaused.
        renderer.apply(.pause)
        try await pumpUntil(renderer, "window.__received.paused === true")
        renderer.apply(.play)
        try await pumpUntil(renderer, "window.__received.paused === false")

        // Property deltas flow through applyProperties.
        renderer.apply(.applyProperties(["speed": .number(4)]))
        try await pumpUntil(renderer, "window.__received.props.length >= 2")
        let delta = try await json(renderer, "window.__received.props[window.__received.props.length-1]")
        #expect((delta["speed"] as? [String: Any])?["value"] as? Double == 4)
        #expect(delta["tint"] == nil)

        renderer.teardown()
    }

    @Test func nonFileNavigationIsBlocked() async throws {
        let dir = try makeFixture()
        defer { try? FileManager.default.removeItem(at: dir) }

        let renderer = WebRenderer()
        let context = RenderContext(displayID: 1, size: .init(width: 320, height: 200), scale: 2, initiallyPaused: false)
        try await renderer.load(LoadedContent(type: .web, url: dir), context: context)

        _ = try? await evaluate(renderer, "window.location.href = 'https://example.com'; 0")
        try? await Task.sleep(for: .milliseconds(300))
        let href = try await #require(try await evaluate(renderer, "window.location.href") as? String)
        #expect(href.hasPrefix("file:"), "expected navigation to stay local, got \(href)")

        renderer.teardown()
    }

    @Test func missingEntryThrows() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gp-empty-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let renderer = WebRenderer()
        let context = RenderContext(displayID: 1, size: .init(width: 100, height: 100), scale: 1, initiallyPaused: false)
        await #expect(throws: Error.self) {
            try await renderer.load(LoadedContent(type: .web, url: dir), context: context)
        }
    }

    // MARK: - Helpers

    private func json(_ renderer: WebRenderer, _ expression: String) async throws -> [String: Any] {
        let raw = try await evaluate(renderer, "JSON.stringify(\(expression))")
        let string = try #require(raw as? String)
        let object = try JSONSerialization.jsonObject(with: Data(string.utf8))
        return try #require(object as? [String: Any])
    }

    /// Polls the page until `condition` is truthy (evaluateJavaScript calls
    /// are async relative to our dispatches).
    private func pumpUntil(
        _ renderer: WebRenderer,
        _ condition: String,
        timeout: Duration = .seconds(5)
    ) async throws {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if let result = try? await evaluate(renderer, "(\(condition)) ? 1 : 0"),
               (result as? Int) == 1 {
                return
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        Issue.record("timed out waiting for: \(condition)")
    }
}
