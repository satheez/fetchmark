# Fetchmark

<img src="assets/AppIcon.png" alt="" width="96" align="right">

A small, free app for Mac and Windows that downloads videos and audio from YouTube and more than a thousand other sites. Paste a link, pick a quality, and it saves the file. It's built on [yt-dlp](https://github.com/yt-dlp/yt-dlp), and the app is available in English and Tamil.

Website: https://satheez.dev/apps/fetchmark/

[![Tests](https://github.com/satheez/fetchmark/actions/workflows/ci.yml/badge.svg)](https://github.com/satheez/fetchmark/actions/workflows/ci.yml)
[![Licence: MIT](https://img.shields.io/badge/licence-MIT-6B1D2E.svg)](LICENSE)
![Mac and Windows](https://img.shields.io/badge/Mac%20%7C%20Windows-6C7780.svg)

## Screenshots

| Mac | Windows |
| --- | --- |
| ![Fetchmark on a Mac: a video with its choices](docs/images/mac-download.png) | ![Fetchmark on Windows: a video with its choices](docs/images/windows-download.png) |
| ![Getting a video's details on a Mac](docs/images/mac-fetching.png) | ![Getting a video's details on Windows](docs/images/windows-fetching.png) |
| ![Downloads on a Mac, with length and size](docs/images/mac-downloads.png) | ![Downloads on Windows, with length and size](docs/images/windows-downloads.png) |
| ![History on a Mac, grouped by day](docs/images/mac-history.png) | ![History on Windows, grouped by day](docs/images/windows-history.png) |
| ![Fetchmark in Tamil on a Mac](docs/images/mac-download-tamil.png) | ![Fetchmark in Tamil on Windows](docs/images/windows-download-tamil.png) |
| ![Settings on a Mac](docs/images/mac-settings.png) | ![Settings on Windows](docs/images/windows-settings.png) |

Every picture is made by the app itself on GitHub's Mac and Windows machines, so they always show the current version. All of them are in [docs/images](docs/images).

> **Please read:** only download videos you own or have permission to save. Downloading can go against YouTube's Terms of Service, and those of other sites, and copyright still applies to what you save. You are responsible for how you use Fetchmark.

## What it does

- **Paste and go:** paste a link (or copy one, and Fetchmark offers it), see the title, length, thumbnail and best quality on offer, and download. Pasting a new link while one is loading switches to the new one, and after you click Download the box is ready for the next link.
- **Video quality:** best available, best for any player (H.264, plays everywhere), or 4K, 1440p, 1080p, 720p, 480p and 360p. Fetchmark only lists the qualities a video actually has, with their frame rates (for example "Full HD, 60 fps"), so a 1080p video never offers 4K. Save as MP4 or MKV.
- **Size before you download:** each quality shows about how big the file will be, when the site says, and so does the Download button.
- **Audio only:** M4A, MP3 (best quality), Opus, FLAC or WAV.
- **Subtitles:** add them to the video or save them as .srt files, in the languages you choose, with or without the auto-generated ones.
- **Part of a video:** download just a stretch, like 1:30 to 4:00.
- **Sponsored segments:** on YouTube, mark them as chapters or cut them out, using the community's [SponsorBlock](https://sponsor.ajay.app) data.
- **Cover picture, chapters and details:** added to the file, so music players and video apps show them.
- **Playlists:** see every video in a playlist, tick the ones you want, and download them together.
- **Members-only and age-restricted videos:** use your sign-in from a browser on the same computer, for videos you can already watch there.
- **Speed limit and proxy:** in Settings, if you need them.
- **Several at once:** up to three downloads run together, with progress, speed, time left, the video's length and the file's size.
- **Pause and resume:** one download or all of them. If the connection drops, or Fetchmark or the computer stops, the download is still in the list and carries on from where it was. (A download of only part of a video can't be paused; it starts again.)
- **No accidental duplicates:** if you already have a video in the same quality, Fetchmark asks whether to replace it or keep both. Another quality of the same video is saved beside the first.
- **History:** grouped by day. Search what you've downloaded, open it, show it in its folder, or download it again.
- **Only supported sites:** links to sites yt-dlp doesn't support are turned down at once, without trying to download.
- **Gentle on sites:** looking up more than 60 links in a minute pauses Paste and Get info for a minute.
- **English and Tamil.**
- **Keeps itself working:** YouTube changes often, so Fetchmark fetches the latest yt-dlp on first launch, and you can update it from Settings with one click.

## Sites it works with

YouTube, Vimeo, TikTok, Instagram, X (Twitter), Facebook, Reddit, Twitch, SoundCloud, Bandcamp, Dailymotion, Bilibili, Rumble, Bluesky, the Internet Archive, TED and well over a thousand more. yt-dlp keeps the [full list of supported sites](https://github.com/yt-dlp/yt-dlp/blob/master/supportedsites.md). Sites change often, so a site on the list can stop working until yt-dlp is updated. Sites that lock their videos with DRM, such as Netflix, Disney+ and Spotify, can't be downloaded.

## Install

Download the latest version from the [Releases page](https://github.com/satheez/fetchmark/releases).

### Mac (macOS 14 or later, Apple silicon or Intel)

1. Download **Fetchmark-…-mac.zip**, open it, and drag **Fetchmark** into **Applications**.
2. The first time, macOS says it can't check the app, because Fetchmark isn't registered with Apple's paid developer program. Right-click Fetchmark and choose **Open**, or go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.

### Windows (Windows 10 or 11, 64-bit)

1. Download **Fetchmark-…-windows-x64.zip**, unzip it, and open **Fetchmark.exe**.
2. If Windows says it protected your PC, click **More info**, then **Run anyway**.

### First launch

Fetchmark downloads the engine it needs, about 120 MB: yt-dlp, FFmpeg and Deno, straight from their publishers. It checks every file against the checksum its publisher posts. This takes a minute, once.

## Questions

**A video won't download.** YouTube changes often. Go to **Settings > Download engine** and click **Update**, then try again.

**Where do files go?** To **Movies/Fetchmark** on a Mac and **Videos\Fetchmark** on Windows, unless you choose another folder in Settings.

**Does it send my data anywhere?** No. It talks only to the video sites you paste links from (for the video and the site's own icon), to the engine's download pages, and to SponsorBlock if you turn that option on. If you choose a browser in **Settings > Sign-in and network**, it reads that browser's cookies on your computer and sends them only to the site you download from.

**Why isn't 4K offered?** Fetchmark only shows the qualities the video has. Many videos stop at 1080p.

## Building it yourself

See [CONTRIBUTING.md](CONTRIBUTING.md). In short: `./mac/build.sh --run` on a Mac, and `./windows/build.ps1` on Windows.

## Credits

Fetchmark is a window around [yt-dlp](https://github.com/yt-dlp/yt-dlp), which does the hard work, with [FFmpeg](https://ffmpeg.org) and [Deno](https://deno.com). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Licence

Fetchmark is free and open source under the **MIT License**. Copyright (c) 2026 Satheez. The full text is in [LICENSE](LICENSE).

In plain words, you may:

- use Fetchmark for anything, at home or at work, free of charge;
- copy it and share it with others;
- change it, build on it, and publish or sell your own version.

The one condition is that the copyright line and the licence text stay with every copy, including changed versions. Fetchmark comes **with no warranty**: the authors aren't responsible for any problem it causes.

### What the licence doesn't cover

- **The programs Fetchmark downloads** keep their own licences: yt-dlp (The Unlicense), FFmpeg (LGPL 2.1 or later on Windows, GPL 2 or later on Mac) and Deno (MIT). Fetchmark doesn't bundle them; it downloads them from their publishers on first launch and runs them as separate programs, so their licences don't change Fetchmark's. Details are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- **The libraries inside the Windows app** (Microsoft.Data.Sqlite and SQLitePCLRaw, MIT and Apache 2.0; SQLite, public domain) are listed there too.
- **The videos and music you download** aren't covered by Fetchmark's licence at all. They belong to whoever made them, and copyright and each site's terms still apply.
