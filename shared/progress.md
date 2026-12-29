# Progress lines

Both apps start yt-dlp with these options and read its standard output one line at a time:

```
--newline --no-quiet --progress --progress-delta 0.2 --no-simulate
--progress-template "download:FM|%(progress.status)s|%(progress.downloaded_bytes)s|%(progress.total_bytes)s|%(progress.total_bytes_estimate)s|%(progress.speed)s|%(progress.eta)s"
--print "after_move:FMDONE|%(filepath)s"
```

| Line | Meaning |
|---|---|
| `FM|downloading|1048576|10485760|NA|524288.3|18` | Status, bytes so far, total bytes, estimated total, bytes per second, seconds left. `NA` means unknown. Numbers can have a decimal point. |
| `FM|finished|...` | One file (video or audio part) finished downloading. |
| `[download] /path/to/file.mp4 has already been downloaded` | The folder already had this file, so yt-dlp left it alone. When it is the final file and nothing was downloaded before, the app doesn't say "Done": it saves beside it or asks. |
| `FMDONE|/path/to/file.mp4` | Everything is done, and this is the final file. |
| `[Merger] ...`, `[ExtractAudio] ...`, `[EmbedSubtitle] ...`, `[FixupM3u8] ...` | ffmpeg is joining or converting: the app shows "Processing". |

`--no-quiet` is needed because `--print` silences yt-dlp, and with it the `[Merger]` lines. `--progress-delta` keeps it to five lines a second.

Anything else is ignored. Errors come on standard error, in lines that start with `ERROR:`; `errors.json` turns them into friendly messages.

To pause, the apps stop yt-dlp and keep its `.part` files; to resume, they run the same command again, and yt-dlp asks the site only for the rest. The folder, file name and format have to stay the same, so they are kept with the download. A part of a video (`--download-sections`) can't carry on, so it can't be paused.

A video download has two parts (video, then audio), so yt-dlp counts to 100% twice. The apps show one bar: the picture is nearly all of the bytes and comes first, so it fills the bar to 95% and the sound does the rest. Audio-only downloads and parts of a video come as one file, which fills the whole bar. Beside the bar, the apps show the bytes so far and the total yt-dlp gives.

`shared/tests/progress-cases.json` holds example lines with the result each app must parse. Both apps' tests read it.
