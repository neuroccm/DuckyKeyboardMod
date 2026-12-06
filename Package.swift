// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DuckyKeyboardMod",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "DuckyCore",
            targets: ["DuckyCore"]
        ),
        .executable(
            name: "DuckyKeyboardMod",
            targets: ["DuckyKeyboardMod"]
        )
    ],
    targets: [
        .target(
            name: "DuckyCore",
            dependencies: [],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices")
            ]
        ),
        .executableTarget(
            name: "DuckyKeyboardMod",
            dependencies: ["DuckyCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "DuckyCoreTests",
            dependencies: ["DuckyCore"]
        )
    ]
)
