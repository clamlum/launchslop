// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "launchslop",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .library(name: "MenuProtocol", targets: ["MenuProtocol"]),
        .executable(name: "menu-daemon", targets: ["MenuDaemon"]),
        .executable(name: "menu-cli", targets: ["MenuCLI"]),
    ],
    targets: [
        .target(
            name: "MenuProtocol",
            path: "Sources/MenuProtocol"
        ),
        .executableTarget(
            name: "MenuDaemon",
            dependencies: ["MenuProtocol"],
            path: "Sources/MenuDaemon"
        ),
        .executableTarget(
            name: "MenuCLI",
            dependencies: ["MenuProtocol"],
            path: "Sources/MenuCLI"
        ),
    ]
)
