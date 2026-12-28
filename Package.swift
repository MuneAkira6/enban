// swift-tools-version:6.0
// 先跑 sh scripts/setup-vlc.sh 取 libVLC，再 swift build；做成 app 用 sh scripts/build-app.sh。
import PackageDescription

let vlc = Context.packageDirectory + "/vendor/vlc"
let swift: [SwiftSetting] = [
    .swiftLanguageMode(.v5), .unsafeFlags(["-Xcc", "-I\(vlc)/include", "-Xcc", "-DGL_SILENCE_DEPRECATION"]),
]
let link: [LinkerSetting] = [
    .unsafeFlags(["-L\(vlc)/lib", "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
    .linkedLibrary("vlc"), .linkedLibrary("vlccore"),
]

let package = Package(
    name: "Enban",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CVLC", cSettings: [.unsafeFlags(["-I\(vlc)/include"])]),
        .executableTarget(
            name: "Enban", dependencies: ["CVLC"],
            swiftSettings: swift,
            linkerSettings: link),
        .testTarget(
            name: "EnbanTests", dependencies: ["Enban"],
            swiftSettings: swift,
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "\(vlc)/lib"])]),
    ]
)
