# Music Downloader

A small native macOS app for downloading **audio only** with [yt-dlp](https://github.com/yt-dlp/yt-dlp)
and [ffmpeg](https://ffmpeg.org), plus Spotify links through [spotDL](https://github.com/spotDL/spotify-downloader).
Paste a link, pick a format, press Download.

## Features

- **Onboarding** checks for Homebrew, yt-dlp, ffmpeg, deno and spotDL, and installs any that are missing with one click.
- **Spotify**: paste a Spotify track, album, playlist or artist link (or a `spotify:` URI) like any other link. See [Spotify](#spotify).
- **Formats**: MP3, M4A, Opus, FLAC, WAV, or the original stream without re-encoding. Bitrate choice for lossy formats.
- **Option toggles** (each one remembered between launches):

  | Toggle | yt-dlp flag |
  | --- | --- |
  | Extract audio (always on) | `-x` |
  | Embed metadata | `--embed-metadata` |
  | Embed thumbnail | `--embed-thumbnail --convert-thumbnails jpg` |
  | Square album art | crops the cover to 1:1 with ffmpeg |
  | Split "Artist - Title" | `--parse-metadata "title:%(artist)s - %(title)s"` |
  | Download whole playlist | `--yes-playlist` for a video inside a playlist, and fills album and track number from the playlist. Playlist tracks always go to `<playlist name>/01 - Artist - Title.mp3` |
  | Embed chapters | `--embed-chapters` |
  | Split by chapters | `--split-chapters` |
  | Cut non-music parts | `--sponsorblock-remove music_offtopic` |
  | Skip already downloaded | `--download-archive` |

- **Queue**: paste several links at once. Each one shows its progress, speed and time left, with Cancel, Retry, Show in Finder and a log. A link that's already in the queue isn't added twice.
- **Safe quitting**: quitting or closing the window while downloads run asks first; closing the window keeps them going in the background.
- **Settings** (⌘,):
  - **General**: save folder, and a System, Light or Dark theme.
  - **Dependencies**: installed versions, Check for Updates, Update All or one tool at a time (`brew upgrade` for the Homebrew tools; `pipx upgrade spotdl` plus a fresh copy of spotDL's own yt-dlp), and Run Setup Again.
  - **Advanced**: file name template, cookies from your browser for age-restricted audio, reset options, clear download history.

## Requirements

- macOS 14 or later.
- [Homebrew](https://brew.sh). The app installs yt-dlp, ffmpeg and deno through it, and pipx for spotDL (`pipx install spotdl`). spotDL is optional and only needed for Spotify links.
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
  Dependencies.swift         Finding, installing and updating the tools (Homebrew, pipx)
  Downloader.swift           yt-dlp and spotDL arguments, the download queue, progress parsing
  ProcessRunner.swift        Runs command-line tools and streams their output
  Views/                     Onboarding, main window, Settings, shared rows
Resources/                   Info.plist, app icon
scripts/build-app.sh         Builds and packages the .app
scripts/make-icon.swift      Draws the icon again (swift scripts/make-icon.swift)
```

## Supported sites

Anything yt-dlp supports: YouTube, YouTube Music, SoundCloud, Bandcamp and
[about 1,800 others](https://github.com/yt-dlp/yt-dlp/blob/master/supportedsites.md).
Playlists, albums and sets from these work too.

Apple Music, Tidal and Deezer don't work: their music is DRM-protected and yt-dlp refuses it on purpose.
Some SoundCloud tracks, usually label uploads, are also DRM-protected. In a playlist those tracks are
skipped and the rest still download; the app marks the playlist with an orange warning that says how
many tracks failed.

## Spotify

Spotify's own audio is DRM-protected, so Spotify links go to [spotDL](https://github.com/spotDL/spotify-downloader)
instead of yt-dlp. spotDL reads the track list and tags (title, artists, album, track number, year,
cover) from Spotify without needing your account, then downloads the matching song from YouTube Music.

- Track links save as `Artist - Title.mp3`; album, playlist and artist links save to
  `<name>/01 - Artist - Title.mp3`.
- Format, quality, Embed thumbnail (the Spotify album cover), Cut non-music parts and Skip already
  downloaded apply. Tags are always written. The other toggles and the file name template are yt-dlp only.
- Rarely, YouTube Music has no match, or a different version of the song. Tracks without a match are
  listed in the job's warning; everything else in the playlist still downloads.
- Private playlists can't be read.

## Note

Download only content you have the right to download.
