// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CascadeDrop",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "CascadeDrop", targets: ["CascadeDrop"]),
        .library(name: "CascadeDropCore", targets: ["CascadeDropCore"])
    ],
    targets: [
        .target(
            name: "CascadeDropCore",
            path: "Sources/CascadeDropCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedFramework("QuartzCore")
            ]
        ),
        .executableTarget(
            name: "CascadeDrop",
            dependencies: ["CascadeDropCore"],
            path: "Sources/CascadeDrop"
        ),
        .testTarget(
            name: "CascadeDropTests",
            dependencies: ["CascadeDropCore"],
            path: "Tests/CascadeDropTests"
        )
    ]
)
