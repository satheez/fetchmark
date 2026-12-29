# Contributing

## How the repository is laid out

| Folder | What's in it |
| --- | --- |
| `shared/` | What both apps use: formats (`presets.json`), the engine downloads (`engine.json`), error messages (`errors.json`), progress lines (`progress.json`), popular sites (`sites.json`), text in English and Tamil (`strings/`), and test cases (`tests/`). `icons.md` says how site icons are loaded; please don't add logos to the repository |
| `mac/` | The Mac app: Swift and SwiftUI, built with Swift Package Manager |
| `windows/` | The Windows app: C# and WPF on .NET 10 |
| `scripts/check-shared.mjs` | Checks `shared/` and runs every test case against a small reference version |

The rule: anything both apps must agree on goes in `shared/`, with a test case in `shared/tests/`. Both apps' tests run those same cases, so they can't drift apart.

## Building

- **Shared:** `node scripts/check-shared.mjs`
- **Mac** (macOS 14+, Xcode 16 or the Swift 6 toolchain): `./mac/build.sh` tests and builds `mac/build/Fetchmark.app`. `./mac/build.sh --run` also opens it.
- **Windows** (the .NET 10 SDK): `./windows/build.ps1` tests and builds `windows/out/x64/Fetchmark.exe`.

## Adding text

Add the key to both `shared/strings/en.json` and `shared/strings/ta.json`. The shared check fails if a key is missing from either.

## Making a release

1. Put the new version in `mac/Resources/Info.plist` (`CFBundleShortVersionString` and `CFBundleVersion`) and `windows/Directory.Build.props` (`<Version>`).
2. Add a `## <version>` section at the top of `CHANGELOG.md`.
3. Commit and push, then either press **Run workflow** on GitHub under **Actions > Release**, or push a tag: `git tag v0.1.0 && git push origin v0.1.0`.
4. The release is saved as a draft. Read it over under **Releases**, then press **Publish release**. That makes the tag too, and the files stay exactly as they were in the draft.

The Release workflow checks that the version, the two version numbers and the changelog agree, builds the Mac app (for Apple silicon and Intel) and the Windows app, and adds both zips with their SHA-256 checksums to a GitHub release.
