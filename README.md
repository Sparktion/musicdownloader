# Music Downloader

A small native macOS app for downloading **audio only** with [yt-dlp](https://github.com/yt-dlp/yt-dlp)
and [ffmpeg](https://ffmpeg.org). Paste a link, pick a format, press Download.

## Features

- **Onboarding** checks for Homebrew, yt-dlp, ffmpeg and deno, and installs any that are missing with one click.
- **Formats**: MP3, M4A, Opus, FLAC, WAV, or the original stream without re-encoding. Bitrate choice for lossy formats.
- **Option toggles** (each one remembered between launches):

  | Toggle | yt-dlp flag |
  | --- | --- |
  | Extract audio (always on) | `-x` |
  | Embed metadata | `--embed-metadata` |
  | Embed thumbnail | `--embed-thumbnail --convert-thumbnails jpg` |
  | Square album art | crops the cover to 1:1 with ffmpeg |
  | Split "Artist - Title" | `--parse-metadata "title:%(artist)s - %(title)s"` |
  | Download whole playlist | `--yes-playlist`: saves to `<playlist name>/01 - Artist - Title.mp3` and fills album and track number from the playlist |
  | Embed chapters | `--embed-chapters` |
  | Split by chapters | `--split-chapters` |
  | Cut non-music parts | `--sponsorblock-remove music_offtopic` |
  | Skip already downloaded | `--download-archive` |

- **Queue**: paste several links at once. Each one shows its progress, speed and time left, with Cancel, Retry, Show in Finder and a log.
- **Settings** (⌘,):
  - **General**: save folder, and a System, Light or Dark theme.
  - **Dependencies**: installed versions, Check for Updates, Update All or one tool at a time (`brew upgrade`), and Run Setup Again.
  - **Advanced**: file name template, cookies from your browser for age-restricted audio, reset options, clear download history.

## Requirements

- macOS 14 or later.
- [Homebrew](https://brew.sh). The app installs yt-dlp, ffmpeg and deno through it.
- To build: Swift 5.9 or later. The Command Line Tools are enough (`xcode-select --install`); full Xcode is not needed.

## Build and install

```bash
gh repo clone Sparktion/musicdownloader
cd musicdownloader
scripts/build-app.sh --install
```

This builds `dist/Music Downloader.app` and copies it to `~/Applications`. Leave off `--install` to only build.
For a quick run during development, use `swift run`.

The app is signed ad hoc, so it only runs on the Mac that built it. If macOS blocks the app on first launch, right-click it, choose **Open**, then click **Open** again.

## Project layout

```
Sources/MusicDownloader/
  MusicDownloaderApp.swift   App, windows, theme
  AppSettings.swift          Settings keys, defaults, formats, option list
  Dependencies.swift         Finding, installing and updating the tools with Homebrew
  Downloader.swift           yt-dlp arguments, the download queue, progress parsing
  ProcessRunner.swift        Runs command-line tools and streams their output
  Views/                     Onboarding, main window, Settings, shared rows
Resources/                   Info.plist, app icon
scripts/build-app.sh         Builds and packages the .app
scripts/make-icon.swift      Draws the icon again (swift scripts/make-icon.swift)
```

## Supported sites

Anything yt-dlp supports: YouTube, YouTube Music, SoundCloud, Bandcamp and
[about 1,800 others](https://github.com/yt-dlp/yt-dlp/blob/master/supportedsites.md).
Playlists, albums and sets from these work when **Download whole playlist** is on.

**Spotify does not work.** Its music is DRM-protected and yt-dlp refuses it on purpose. The same
applies to Apple Music, Tidal and Deezer. Some SoundCloud tracks, usually label uploads, are also
DRM-protected. In a playlist those tracks are skipped and the rest still download; the app marks the
playlist with an orange warning that says how many tracks failed.

## Note

Download only content you have the right to download.
