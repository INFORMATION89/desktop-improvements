// swift-tools-version:5.9
import Foundation
import PackageDescription

// The Rust static library is produced by `scripts/build-macos.sh` (or
// `cargo build --release -p di-ffi`) at the repository root.
let packageDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let repositoryRoot = packageDirectory
    .deletingLastPathComponent()
    .deletingLastPathComponent()
let rustLibraryDirectory = repositoryRoot
    .appendingPathComponent("target/release")
    .path

// SwiftPM records the deployment target as the SDK version unless the linker
// is told otherwise, which makes macOS treat the app as a legacy build (no
// Liquid Glass). When SDKROOT is set, pass the real SDK version explicitly.
let sdkVersion: String? = {
    guard let root = ProcessInfo.processInfo.environment["SDKROOT"] else { return nil }
    let name = URL(fileURLWithPath: root).lastPathComponent
    guard name.hasPrefix("MacOSX"), name.hasSuffix(".sdk") else { return nil }
    let version = name.dropFirst("MacOSX".count).dropLast(".sdk".count)
    return version.isEmpty ? nil : String(version)
}()

var appLinkerSettings: [LinkerSetting] = [
    .unsafeFlags(["-L", rustLibraryDirectory, "-ldesktop_improvements"])
]
if let sdkVersion {
    appLinkerSettings.append(.unsafeFlags([
        "-Xlinker", "-platform_version",
        "-Xlinker", "macos",
        "-Xlinker", "14.0",
        "-Xlinker", sdkVersion,
    ]))
}

let package = Package(
    name: "DesktopImprovements",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "DesktopImprovements", targets: ["DesktopImprovements"])
    ],
    targets: [
        .target(
            name: "DICore",
            path: "Sources/DICore",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "DesktopImprovements",
            dependencies: ["DICore"],
            path: "Sources/DesktopImprovements",
            linkerSettings: appLinkerSettings
        ),
    ]
)
