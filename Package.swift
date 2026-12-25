// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TypeAndSpeak",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "TypeAndSpeak", targets: ["TypeAndSpeak"])],
    targets: [
        .executableTarget(name: "TypeAndSpeak")
    ]
)
