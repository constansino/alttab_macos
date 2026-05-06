// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "AltTabMac",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "AltTabMac", targets: ["AltTabMac"])
    ],
    targets: [
        .executableTarget(
            name: "AltTabMac",
            path: "Sources/AltTabMac",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("ScreenCaptureKit")
            ]
        )
    ]
)
