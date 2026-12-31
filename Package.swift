// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AIQuotaMeter",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "QuotaCore"),
        .executableTarget(name: "App", dependencies: ["QuotaCore"]),
        .executableTarget(name: "Checks", dependencies: ["QuotaCore"]),
    ]
)
