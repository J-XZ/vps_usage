// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "vps-usage",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "VPSUsage", targets: ["VPSUsage"])
    ],
    targets: [
        .executableTarget(
            name: "VPSUsage",
            path: "Sources/VPSUsage"
        )
    ]
)
