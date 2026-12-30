// swift-tools-version:5.10
// Tile – Fenster an Ränder und Ecken ziehen, randlos einrasten, Snap Assist.
//
// Drei Ziele:
//  - TileKern:    reine Logik (Zonen, Geometrie, Erkennung) – ohne AppKit, voll prüfbar
//  - Tile:        die Menüleisten-App (AppKit, Bedienungshilfen, ScreenCaptureKit)
//  - TileKernTests: Tests für den Kern, `swift test`
import PackageDescription

let package = Package(
    name: "Tile",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "TileKern"),
        .executableTarget(
            name: "Tile",
            dependencies: ["TileKern"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(name: "TileKernTests", dependencies: ["TileKern"]),
    ]
)
