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
        // Live sessions in chats (voice chats): signalling plus LiveKit media. Separate so the
        // command line tool doesn't carry WebRTC.
        .library(name: "AltAminoLive", targets: ["AltAminoLive"]),
        // Command line tool for checking the core against the live server from a Mac.
        .executable(name: "amino", targets: ["amino"]),
    ],
    dependencies: [
        // 2.19.0 is the version the ios-xp tweak ships and was tested against AltAmino's server.
        .package(url: "https://github.com/livekit/client-sdk-swift.git", exact: "2.19.0"),
    ],
    targets: [
        .target(name: "AminoKit"),
        .target(name: "AltAminoCore", dependencies: ["AminoKit"]),
        .target(name: "AltAminoLive", dependencies: [
            "AltAminoCore",
            .product(name: "LiveKit", package: "client-sdk-swift"),
        ]),
        .executableTarget(name: "amino", dependencies: ["AltAminoCore"]),
    ]
)
