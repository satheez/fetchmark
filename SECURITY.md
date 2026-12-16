# Security

If you find a security problem in Fetchmark, please don't open a public issue. Use **Report a vulnerability** on the repository's Security tab, and I'll reply there.

## What Fetchmark does to stay safe

- It downloads yt-dlp, FFmpeg and Deno only from their publishers' own release pages, over HTTPS, and refuses any file whose SHA-256 doesn't match the checksum file the publisher posts next to it.
- It runs yt-dlp with a list of arguments, never through a shell, and puts `--` before the link, so a pasted link can't add options or commands.
- It ignores any yt-dlp config files on the computer (`--ignore-config`).
- It keeps everything (the engine, history, settings) in its own folder, and sends nothing anywhere except to the video sites you paste links from and the engine download pages.
