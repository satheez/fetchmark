# Changelog

## 0.2.0 (2026-12-29)

- A new look: burgundy and slate on light grey, with every quality and option in view at once. The app is always light now, so the Theme setting is gone.
- A new icon in the same colours.
- The progress bar of a video no longer jumps from half full to finished: the picture fills most of it and the sound the rest. The bytes so far are shown beside it.
- Pause and resume downloads, one at a time or all together. Unfinished downloads are still in the list after Fetchmark or the computer stops, and carry on from where they were.
- If you already have a video in the same quality, Fetchmark asks whether to replace it or keep both. When you replace a file, the old one stays until the new one is complete.
- Fixed: downloading another quality of a video you already had said "Done" without downloading anything. It is now saved beside the first, like "Title (720p).mp4".
- Each quality shows about how big the file will be.
- Links show the icon of the site they come from, loaded from the site itself.
- Fixed: "Processing…" now shows while a download is being joined or converted.
- Fixed on Mac: Retry uses the sign-in, proxy and speed limit that are in Settings now, not the ones from when the download was added.

## 0.1.0 (2026-12-16)

The first version, for Mac and Windows.

- Paste a YouTube link, see the title, length and thumbnail, pick a format and download.
- Formats: best video (MP4), 1080p, 720p, 480p, audio as M4A or MP3.
- Playlists: tick the videos you want, or select all.
- Subtitles: download them with the video, in the language you pick.
- Several downloads at once, with progress, speed and time left. Cancel or retry any of them.
- History you can search, with Open, Show in folder and Download again.
- English and Tamil, light and dark.
- Fetches yt-dlp, FFmpeg and Deno on first launch, checks their checksums, and updates them from Settings.
- Works with YouTube and more than a thousand other sites, listed on the Download page.
- More choices: 4K, 1440p and 360p, a "plays anywhere" H.264 option, MP4 or MKV, and audio as Opus, FLAC or WAV. Only the qualities a video has are shown.
- Subtitles in several languages, added to the video or saved as .srt, with or without auto-generated ones.
- Download part of a video, mark or cut sponsored segments, and add the cover picture, chapters and details to the file.
- Settings for using your browser's sign-in, a speed limit and a proxy.
- A new logo and a redesigned look on both Mac and Windows.
- The quality list shows each quality with its frame rate, like 4K · 60 fps, and the audio quality of the source.
- A moving picture shows the video details coming from the site to your computer while they load.
- Pasting a new link while one is loading stops the old one and loads the new one.
- Links from sites that yt-dlp doesn't support are turned away before anything is fetched.
- After 60 lookups in a minute, Paste and Get info pause for a minute.
- The link box empties after you start a download, so the next link is ready to paste.
- Downloads show each video's length and size, and you can remove any of them.
- History is grouped by day.
