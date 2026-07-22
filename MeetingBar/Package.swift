// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MeetingBar",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(path: "../MeetingBarCore"),
    ],
    targets: [
        .target(
            name: "MeetingBarKit",
            dependencies: [.product(name: "MeetingBarCore", package: "MeetingBarCore")]
        ),
        .executableTarget(
            name: "MeetingBar",
            dependencies: ["MeetingBarKit"]
        ),
        .testTarget(
            name: "MeetingBarKitTests",
            dependencies: ["MeetingBarKit"]
        ),
    ]
)
