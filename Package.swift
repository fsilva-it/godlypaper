// swift-tools-version: 6.0
import PackageDescription

// Module boundaries mirror docs/ARCHITECTURE.md. Targets may graduate to
// standalone packages later; the dependency graph below is the contract:
//
//   GPCore ← WallpaperEngine ← { VideoRenderer, WebRenderer }
//   GPCore ← LibraryKit ← GalleryKit
//   GodlyPaperUI depends on all of the above
//   GodlyPaperApp (executable) wires everything together

let package = Package(
    name: "GodlyPaper",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "GodlyPaperApp", targets: ["GodlyPaperApp"]),
    ],
    dependencies: [
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", from: "0.9.19"),
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        .target(name: "GPCore"),
        .target(name: "WallpaperEngine", dependencies: ["GPCore"]),
        .target(name: "VideoRenderer", dependencies: ["WallpaperEngine"]),
        .target(
            name: "WebRenderer",
            dependencies: ["WallpaperEngine"],
            resources: [.copy("Resources/we-shim.js")]
        ),
        .target(
            name: "LibraryKit",
            dependencies: ["GPCore", .product(name: "ZIPFoundation", package: "ZIPFoundation")]
        ),
        .target(name: "GalleryKit", dependencies: ["LibraryKit"]),
        .target(name: "GodlyPaperUI", dependencies: [
            "GPCore", "WallpaperEngine", "VideoRenderer", "WebRenderer",
            "LibraryKit", "GalleryKit",
        ]),
        .executableTarget(name: "GodlyPaperApp", dependencies: [
            "GodlyPaperUI", "WallpaperEngine", "VideoRenderer",
            .product(name: "Sparkle", package: "Sparkle"),
        ]),
        .testTarget(name: "WallpaperEngineTests", dependencies: ["WallpaperEngine"]),
        .testTarget(name: "WebRendererTests", dependencies: ["WebRenderer"]),
        .testTarget(name: "LibraryKitTests", dependencies: ["LibraryKit"]),
        .testTarget(name: "GalleryKitTests", dependencies: ["GalleryKit"]),
    ],
    swiftLanguageModes: [.v6]
)
