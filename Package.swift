// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "LiquidCode",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "LiquidCode", targets: ["LiquidCode"])
    ],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", from: "1.2.0"),
        .package(url: "https://github.com/gonzalezreal/swift-markdown-ui.git", from: "2.4.0"),
        .package(url: "https://github.com/kishikawakatsumi/KeychainAccess.git", from: "4.2.2"),
    ],
    targets: [
        .executableTarget(
            name: "LiquidCode",
            dependencies: [
                .product(name: "SwiftTerm", package: "SwiftTerm"),
                .product(name: "MarkdownUI", package: "swift-markdown-ui"),
                .product(name: "KeychainAccess", package: "KeychainAccess"),
            ],
            path: "Sources/LiquidCode",
            swiftSettings: [.swiftLanguageMode(.v5)],
            // SwiftUI's VideoPlayer wraps AVKit's AVPlayerView; the cross-import
            // overlay alone doesn't link AVKit, which crashes at runtime.
            linkerSettings: [.linkedFramework("AVKit"), .linkedFramework("AVFoundation")]
        )
    ]
)
