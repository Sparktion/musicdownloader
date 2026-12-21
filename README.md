<p align="center">
  <img src="Resources/AppIcon.png" width="128" alt="">
</p>

<h1 align="center">Music Downloader</h1>

<p align="center">
  A small Mac app that saves the audio from a link.<br>
  Paste a link, pick a format, press Download.
</p>

<p align="center">
  <img src="docs/images/main-window.jpg" width="560" alt="The Music Downloader window: a link field, format and quality menus, and option switches">
</p>

## Features

- **Works with links from YouTube, YouTube Music, SoundCloud, Bandcamp, Spotify** and
  [about 1,800 other sites](https://github.com/yt-dlp/yt-dlp/blob/master/supportedsites.md).
- **Whole playlists and albums**, saved in their own folder with track numbers.
- **MP3, M4A, Opus, FLAC or WAV**, with your choice of quality.
- **Tags and cover art** added for you, with the cover cropped square.
- **Simple setup**: the app installs everything it needs on first launch and checks for updates each time it opens.
- **Light and dark mode**, and a queue for several links at once.

## Install

1. Download `Music-Downloader-<version>.dmg` from the [latest release](https://github.com/Sparktion/musicdownloader/releases/latest) and open it.
   (A `.zip` of the same app is there too.)
2. Drag **Music Downloader** onto the **Applications** folder in the window that opens.
3. Open it. The first time, macOS says it can't check the app for malicious software, because the app
   isn't notarized by Apple. Click **Done**, then open **System Settings → Privacy & Security**,
   scroll down and click **Open Anyway** next to Music Downloader. You only do this once.

Needs macOS 14 Sonoma or later, on an Apple silicon or Intel Mac.

## First launch

The setup screen checks for the tools the app uses and installs whatever is missing:

| Tool | What it does |
| --- | --- |
| [Homebrew](https://brew.sh) | Installs the tools below and keeps them up to date |
| [yt-dlp](https://github.com/yt-dlp/yt-dlp) | Gets the audio from a link |
| [FFmpeg](https://ffmpeg.org) | Converts the audio and adds tags and cover art |
| [deno](https://deno.com) | Recommended: yt-dlp needs it for YouTube |
| [spotDL](https://github.com/spotDL/spotify-downloader) | Optional: handles Spotify links |

On a new Mac, click **Install Homebrew and Tools**. Terminal opens and runs Homebrew's official
installer: type your Mac password when it asks (nothing shows as you type), and press Return when it
asks you to. This can take 10 to 15 minutes the first time. When it's done, the app installs the rest
by itself.

If Homebrew is already on your Mac, the app uses it, and setup only takes a minute or two.

## Using it

1. Copy a link to a song, video, playlist or album.
2. Click **Paste** (or paste into the field) and press **Download**.
3. When it's done, click **Show in Finder**.

Music saves to `Music/musicdownloader` in your home folder. Change it under **Settings → General**
(⌘,). Each option has a short explanation: hold the pointer over it.

For every option, Spotify details and fixes for common problems, see the [user guide](docs/GUIDE.md).

## Updates

Each time the app opens, it checks for new versions of its tools in the background. When there are
updates, an orange ⚠︎ icon appears next to the Download button. Click it, then click **Update All**.

To update the app itself, download the newest release and replace the old copy in Applications.

## Build from source

See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## License

Music Downloader is released into the public domain under [the Unlicense](LICENSE).

It doesn't include the tools it uses: it installs them through Homebrew, and each has its own license.

| Tool | License |
| --- | --- |
| [yt-dlp](https://github.com/yt-dlp/yt-dlp) | [Unlicense](https://github.com/yt-dlp/yt-dlp/blob/master/LICENSE) |
| [FFmpeg](https://ffmpeg.org) | [Depends on the build](https://www.ffmpeg.org/legal.html) |
| [deno](https://github.com/denoland/deno) | [MIT](https://github.com/denoland/deno/blob/main/LICENSE.md) |
| [spotDL](https://github.com/spotDL/spotify-downloader) | [MIT](https://github.com/spotDL/spotify-downloader/blob/master/LICENSE) |
| [pipx](https://github.com/pypa/pipx) | [MIT](https://github.com/pypa/pipx/blob/main/LICENSE) |
| [Homebrew](https://github.com/Homebrew/brew) | [BSD-2-Clause](https://github.com/Homebrew/brew/blob/main/LICENSE.txt) |
