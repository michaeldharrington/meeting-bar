// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MeetingBarCore",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "MeetingBarCore", targets: ["MeetingBarCore"]),
    ],
    targets: [
        .target(name: "MeetingBarCore"),
        .testTarget(name: "MeetingBarCoreTests", dependencies: ["MeetingBarCore"]),
    ]
)
