// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MeetingBar",
    platforms: [.macOS(.v14)],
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
            dependencies: ["MeetingBarKit"],
            exclude: ["Info.plist"],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Sources/MeetingBar/Info.plist",
                ])
            ]
        ),
        .testTarget(
            name: "MeetingBarKitTests",
            dependencies: ["MeetingBarKit"]
        ),
    ]
)
