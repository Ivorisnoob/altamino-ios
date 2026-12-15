// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AltAminoCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        // Talking to the AltAmino servers: signing, sessions, endpoints, models, websocket.
        .library(name: "AminoKit", targets: ["AminoKit"]),
        // App state shared by the iOS and macOS apps: sign-in, chat lists, chat rooms.
        .library(name: "AltAminoCore", targets: ["AltAminoCore"]),
        // Command line tool for checking the core against the live server from a Mac.
        .executable(name: "amino", targets: ["amino"]),
    ],
    targets: [
        .target(name: "AminoKit"),
        .target(name: "AltAminoCore", dependencies: ["AminoKit"]),
        .executableTarget(name: "amino", dependencies: ["AltAminoCore"]),
    ]
)
