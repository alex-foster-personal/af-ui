// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AFUI",
    platforms: [.macOS(.v14)],
    products: [.library(name: "AFUI", targets: ["AFUI"])],
    targets: [
        .target(name: "AFUI", path: "Sources/AFUI"),
        .executableTarget(name: "afui-selftest", dependencies: ["AFUI"], path: "Sources/afui-selftest"),
    ]
)
