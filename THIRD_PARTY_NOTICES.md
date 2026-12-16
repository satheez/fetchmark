# Third-party notices

Fetchmark is MIT-licensed (see LICENSE). It doesn't ship any of the programs below inside the app. On first launch it downloads them from their publishers into its own folder, checks each file against the checksum its publisher posts, and runs them as separate programs.

| Program | What Fetchmark uses it for | Licence | Downloaded from |
| --- | --- | --- | --- |
| [yt-dlp](https://github.com/yt-dlp/yt-dlp) | Reads video pages and downloads the files | The Unlicense (public domain) | github.com/yt-dlp/yt-dlp releases |
| [FFmpeg](https://ffmpeg.org) and ffprobe | Joins video and audio, converts audio | LGPL 2.1 or later (Windows builds); GPL 2 or later (Mac builds) | Windows: github.com/BtbN/FFmpeg-Builds; Mac: ffmpeg.martin-riedl.de |
| [Deno](https://deno.com) | Runs the JavaScript that YouTube pages need, for yt-dlp | MIT | github.com/denoland/deno releases |

Because FFmpeg is a separate program that the user's own copy of Fetchmark downloads and runs, its licence doesn't change Fetchmark's. The source for each FFmpeg build is linked from the site it comes from.

The Windows app also includes, inside the app:

| Library | Licence |
| --- | --- |
| [Microsoft.Data.Sqlite](https://github.com/dotnet/efcore) and SQLitePCLRaw | MIT, Apache 2.0 |
| [SQLite](https://sqlite.org) | Public domain |

The Mac app uses the SQLite and CryptoKit libraries that come with macOS.
