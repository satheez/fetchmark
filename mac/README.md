# Fetchmark for Mac

Swift and SwiftUI, built with Swift Package Manager. Needs macOS 14 or later.

| Target | What it is |
| --- | --- |
| `FetchmarkCore` | Everything that isn't a window: reading `shared/`, yt-dlp's options and output, checksums, history (SQLite) |
| `FetchmarkCoreTests` | Runs the cases in `../shared/tests`, the same ones the Windows app's tests run |
| `Fetchmark` | The app |

`./build.sh` tests and builds `build/Fetchmark.app`; `--run` opens it, `--install` copies it to Applications, and `--zip` makes a release zip in `../dist`. You can also open `Package.swift` in Xcode.

The app has two modes the GitHub build uses:

- `Fetchmark --self-test <folder>` downloads the engine into the folder, checks its checksums, runs each part and tries a real download. It writes `self-test.log`.
- `FETCHMARK_SCREENSHOTS=<folder>` saves a PNG of each page with sample content, for the README.

Fetchmark keeps its history and engine in `~/Library/Application Support/Fetchmark`. Set `FETCHMARK_HOME` to use another folder.
