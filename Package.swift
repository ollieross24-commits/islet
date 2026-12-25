// swift-tools-version: 5.9
import PackageDescription

var targets: [Target] = [
    // Pure logic with no Apple UI frameworks, so it can be tested anywhere.
    .target(name: "NotchCore"),
    .testTarget(name: "NotchCoreTests", dependencies: ["NotchCore"]),
]

#if os(macOS)
targets.append(.executableTarget(name: "Islet", dependencies: ["NotchCore"]))
#endif

let package = Package(
    name: "Islet",
    platforms: [.macOS("14.2")],
    targets: targets
)
