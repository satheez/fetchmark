// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Fetchmark",
    platforms: [.macOS(.v14)],
    targets: [
        // The rules shared with the Windows app (shared/): links, yt-dlp options, progress lines,
        // error messages, checksums, video info and history. Foundation and SQLite only, with tests.
        .target(
            name: "FetchmarkCore",
            path: "Sources/FetchmarkCore",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        // The Mac app.
        .executableTarget(
            name: "Fetchmark",
            dependencies: ["FetchmarkCore"],
            path: "Sources/Fetchmark"
        ),
        // Runs the cases in shared/tests, the same ones the Windows tests run.
        .testTarget(
            name: "FetchmarkCoreTests",
            dependencies: ["FetchmarkCore"],
            path: "Tests/FetchmarkCoreTests"
        ),
    ]
)
