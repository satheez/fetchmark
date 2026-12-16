# Fetchmark

<img src="assets/AppIcon.png" alt="" width="96" align="right">

A small, free app for Mac and Windows that downloads videos and audio from YouTube and more than a thousand other sites. Paste a link, pick a quality, and it saves the file. It's built on [yt-dlp](https://github.com/yt-dlp/yt-dlp), and the app is available in English and Tamil.

[![Tests](https://github.com/satheez/fetchmark/actions/workflows/ci.yml/badge.svg)](https://github.com/satheez/fetchmark/actions/workflows/ci.yml)

| Mac | Windows |
| --- | --- |
| ![Fetchmark on a Mac](docs/images/mac-download.png) | ![Fetchmark on Windows](docs/images/windows-download.png) |
| ![Downloads on a Mac](docs/images/mac-downloads.png) | ![Downloads on Windows](docs/images/windows-downloads.png) |

More pictures, including Tamil and dark mode, are in [docs/images](docs/images).

> **Please read:** only download videos you own or have permission to save. Downloading can go against YouTube's Terms of Service, and those of other sites, and copyright still applies to what you save. You are responsible for how you use Fetchmark.

## What it does

- **Paste and go:** paste a link (or copy one, and Fetchmark offers it), see the title, length, thumbnail and best quality on offer, and download.
- **Video quality:** best available, best for any player (H.264, plays everywhere), or 4K, 1440p, 1080p, 720p, 480p and 360p. Fetchmark only shows the qualities a video actually has. Save as MP4 or MKV.
- **Audio only:** M4A, MP3 (best quality), Opus, FLAC or WAV.
- **Subtitles:** add them to the video or save them as .srt files, in the languages you choose, with or without the auto-generated ones.
- **Part of a video:** download just a stretch, like 1:30 to 4:00.
- **Sponsored segments:** on YouTube, mark them as chapters or cut them out, using the community's [SponsorBlock](https://sponsor.ajay.app) data.
- **Cover picture, chapters and details:** added to the file, so music players and video apps show them.
- **Playlists:** see every video in a playlist, tick the ones you want, and download them together.
- **Members-only and age-restricted videos:** use your sign-in from a browser on the same computer, for videos you can already watch there.
- **Speed limit and proxy:** in Settings, if you need them.
- **Several at once:** up to three downloads run together, with progress, speed and time left. Cancel or retry any of them.
- **History:** search what you've downloaded, open it, show it in its folder, or download it again.
- **English and Tamil, light and dark.**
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

**Does it send my data anywhere?** No. It talks only to the video sites you paste links from, to the engine's download pages, and to SponsorBlock if you turn that option on. If you choose a browser in **Settings > Sign-in and network**, it reads that browser's cookies on your computer and sends them only to the site you download from.

**Why isn't 4K offered?** Fetchmark only shows the qualities the video has. Many videos stop at 1080p.

## Building it yourself

See [CONTRIBUTING.md](CONTRIBUTING.md). In short: `./mac/build.sh --run` on a Mac, and `./windows/build.ps1` on Windows.

## Credits

Fetchmark is a window around [yt-dlp](https://github.com/yt-dlp/yt-dlp), which does the hard work, with [FFmpeg](https://ffmpeg.org) and [Deno](https://deno.com). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Licence

MIT. See [LICENSE](LICENSE).
