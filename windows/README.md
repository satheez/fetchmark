# Fetchmark for Windows

C# and WPF on .NET 10, with Windows 11's Fluent look.

| Project | What it is |
| --- | --- |
| `Fetchmark.Core` | Everything that isn't a window: reading `shared/`, yt-dlp's options and output, checksums, history (SQLite) |
| `Fetchmark.Tests` | Runs the cases in `../shared/tests`, the same ones the Mac app's tests run |
| `Fetchmark` | The app |

Build with `./build.ps1` (add `-Zip` for a release zip). The app also has two modes the GitHub build uses:

- `Fetchmark.exe --self-test <folder>` downloads the engine into the folder, checks its checksums, runs each part and tries a real download. It writes `self-test.log`.
- `Fetchmark.exe --screenshots <folder>` saves a PNG of each page with sample content, for the README.

Fetchmark keeps its settings, history and engine in `%LOCALAPPDATA%\Fetchmark`. Set `FETCHMARK_HOME` to use another folder.
