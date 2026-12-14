// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Petalfile",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "PetalCore", targets: ["PetalCore"]),
        .executable(name: "Petalfile", targets: ["Petalfile"]),
    ],
    targets: [
        .target(name: "PetalCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "Petalfile", dependencies: ["PetalCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "PetalCoreTests", dependencies: ["PetalCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
