// GodlyPaper — Wallpaper Engine web API shim.
// Injected at document start into every frame of a web wallpaper. Implements
// the documented WE web wallpaper surface (docs/we-shim-spec.md):
//   window.wallpaperPropertyListener   (page-defined; we call into it)
//   window.wallpaperRegisterAudioListener(cb)   [registered; fed in Phase 2]
//   window.wallpaperRegisterMedia*Listener(cb)  [registered no-op stubs]
// Native <-> page transport:
//   native -> page: window.__godlypaper.dispatch(event, payload)
//   page -> native: webkit.messageHandlers.godlypaper.postMessage({type, body})
(function () {
    "use strict";
    if (window.__godlypaper) { return; }

    var audioCallbacks = [];
    var muted = true;

    function post(type, body) {
        try {
            window.webkit.messageHandlers.godlypaper.postMessage({ type: type, body: body || {} });
        } catch (e) { /* handler unavailable (sub-frame teardown) */ }
    }

    function listener() {
        return window.wallpaperPropertyListener || null;
    }

    function applyMuteState() {
        var media = document.querySelectorAll("video, audio");
        for (var i = 0; i < media.length; i++) { media[i].muted = muted; }
    }

    window.__godlypaper = {
        dispatch: function (event, payload) {
            try {
                var l = listener();
                switch (event) {
                case "applyUserProperties":
                    if (l && typeof l.applyUserProperties === "function") { l.applyUserProperties(payload); }
                    break;
                case "applyGeneralProperties":
                    if (l && typeof l.applyGeneralProperties === "function") { l.applyGeneralProperties(payload); }
                    break;
                case "setPaused":
                    if (l && typeof l.setPaused === "function") { l.setPaused(!!payload); }
                    break;
                case "audio":
                    for (var i = 0; i < audioCallbacks.length; i++) { audioCallbacks[i](payload); }
                    break;
                case "setMuted":
                    muted = !!payload;
                    applyMuteState();
                    break;
                }
            } catch (e) {
                post("log", { level: "error", message: "shim dispatch(" + event + "): " + String(e) });
            }
        }
    };

    window.wallpaperRegisterAudioListener = function (cb) {
        if (typeof cb === "function") { audioCallbacks.push(cb); }
        post("audioListenerRegistered");
    };

    // Media integration stubs (Phase 2): registering must not throw.
    window.wallpaperRegisterMediaStatusListener = function () {};
    window.wallpaperRegisterMediaPropertiesListener = function () {};
    window.wallpaperRegisterMediaThumbnailListener = function () {};
    window.wallpaperRegisterMediaPlaybackListener = function () {};
    window.wallpaperRegisterMediaTimelineListener = function () {};

    // Wallpapers are muted by default; catch media elements as they start.
    document.addEventListener("play", function (e) {
        if (muted && e.target && typeof e.target.muted === "boolean") { e.target.muted = true; }
    }, true);

    // Surface page errors to the native side (renderer event log).
    window.addEventListener("error", function (e) {
        post("log", {
            level: "error",
            message: (e.message || "error") + " @ " + (e.filename || "?") + ":" + (e.lineno || 0)
        });
    });

    post("shimReady");
})();
