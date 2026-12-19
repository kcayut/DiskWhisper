// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "DiskUsageMonitor",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CDisk", linkerSettings: [.linkedFramework("IOKit")]),
        .target(name: "DiskCore", dependencies: ["CDisk"], linkerSettings: [.linkedLibrary("compression")]),
        .executableTarget(name: "DiskMonitor", dependencies: ["DiskCore"]),
        .testTarget(name: "DiskCoreTests", dependencies: ["DiskCore", "DiskMonitor"])
    ]
)
