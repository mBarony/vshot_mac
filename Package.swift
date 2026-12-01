// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "VShot",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "VShotCore", targets: ["VShotCore"]),
        .executable(name: "VShot", targets: ["VShot"])
    ],
    targets: [
        .target(
            name: "VShotCore",
            path: "Sources/VShotCore",
            resources: [
                .copy("Resources/icons")
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreText"),
                .linkedFramework("ImageIO"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedFramework("Vision")
            ]
        ),
        .executableTarget(
            name: "VShot",
            dependencies: ["VShotCore"],
            path: "Sources/VShot",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "VShotTests",
            dependencies: ["VShotCore"],
            path: "Tests/VShotTests"
        )
    ]
)
