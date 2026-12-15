// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FrameFit",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "FrameFitCore", targets: ["FrameFitCore"]),
        .executable(name: "framefit", targets: ["FrameFitCLI"]),
        .executable(name: "FrameFitApp", targets: ["FrameFitApp"])
    ],
    targets: [
        .target(
            name: "FrameFitCore",
            linkerSettings: [
                .linkedFramework("Accelerate"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreText"),
                .linkedFramework("ImageIO"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .executableTarget(
            name: "FrameFitCLI",
            dependencies: ["FrameFitCore"]
        ),
        .executableTarget(
            name: "FrameFitApp",
            dependencies: ["FrameFitCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Photos"),
                .linkedFramework("PhotosUI"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .testTarget(
            name: "FrameFitCoreTests",
            dependencies: ["FrameFitCore"]
        )
    ]
)
