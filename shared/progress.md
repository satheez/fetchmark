# Progress lines

Both apps start yt-dlp with these options and read its standard output one line at a time:

```
--newline --progress --no-simulate
--progress-template "download:FM|%(progress.status)s|%(progress.downloaded_bytes)s|%(progress.total_bytes)s|%(progress.total_bytes_estimate)s|%(progress.speed)s|%(progress.eta)s"
--print "after_move:FMDONE|%(filepath)s"
```

| Line | Meaning |
|---|---|
| `FM|downloading|1048576|10485760|NA|524288.3|18` | Status, bytes so far, total bytes, estimated total, bytes per second, seconds left. `NA` means unknown. Numbers can have a decimal point. |
| `FM|finished|...` | One file (video or audio part) finished downloading. |
| `FMDONE|/path/to/file.mp4` | Everything is done, and this is the final file. |
| `[Merger] ...`, `[ExtractAudio] ...`, `[EmbedSubtitle] ...`, `[FixupM3u8] ...` | ffmpeg is joining or converting: the app shows "Processing". |

Anything else is ignored. Errors come on standard error, in lines that start with `ERROR:`; `errors.json` turns them into friendly messages.

A video download has two parts (video, then audio), so the bar fills twice. The apps count parts: the bar shows `(finishedParts + fraction) / expectedParts`, where `expectedParts` is 2 for a merged video and 1 for audio-only or a single-file format.

`shared/tests/progress-cases.json` holds example lines with the result each app must parse. Both apps' tests read it.
