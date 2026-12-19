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
            linkerSettings: [
                .unsafeFlags(["-L", rustLibraryDirectory, "-ldesktop_improvements"])
            ]
        ),
    ]
)
