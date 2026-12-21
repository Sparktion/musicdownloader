# User guide

- [Options](#options)
- [Formats and quality](#formats-and-quality)
- [Playlists and albums](#playlists-and-albums)
- [Spotify links](#spotify-links)
- [Settings](#settings)
- [Troubleshooting](#troubleshooting)

## Options

Every switch is remembered between launches. The yt-dlp option each one turns on is listed for reference.

| Option | What it does | yt-dlp option |
| --- | --- | --- |
| Extract audio | Always on: the app saves audio only | `-x` |
| Embed metadata | Writes title, artist, album and date tags | `--embed-metadata` |
| Embed thumbnail | Adds the video thumbnail (or Spotify cover) as cover art | `--embed-thumbnail --convert-thumbnails jpg` |
| Square album art | Crops the cover art to a square | crop with FFmpeg |
| Split "Artist - Title" | Reads the artist from titles like "Artist - Song" | `--parse-metadata "title:%(artist)s - %(title)s"` |
| Download whole playlist | For a link to a video inside a playlist, gets the whole playlist and fills album and track number | `--yes-playlist` |
| Embed chapters | Keeps chapter markers in the file | `--embed-chapters` |
| Split by chapters | Saves each chapter as its own file, handy for a full album uploaded as one video | `--split-chapters` |
| Cut non-music parts | Removes intros, talking and other non-music parts marked on SponsorBlock | `--sponsorblock-remove music_offtopic` |
| Skip already downloaded | Doesn't download something again if it's already been saved once | `--download-archive` |

## Formats and quality

| Format | Notes |
| --- | --- |
| MP3 | Plays everywhere |
| M4A | AAC audio; works well with Apple Music |
| Opus | Small files, good quality |
| FLAC | Lossless (converted from the original, so not better than the source) |
| WAV | Uncompressed, no cover art |
| Best (original) | Keeps the original stream without converting it |

**Quality** applies to MP3, M4A and Opus. *Best (VBR)* lets the encoder choose; the numbers set a
fixed bitrate.

## Playlists and albums

A link to a playlist, album or SoundCloud set saves every track in a folder named after it:

```
Music/musicdownloader/
  Playlist Name/
    01 - Artist - Title.mp3
    02 - Artist - Title.mp3
```

If some tracks in a playlist can't be downloaded, the rest still are, and the job shows an orange
warning saying how many failed. Click the job's log to see which.

## Spotify links

Paste a Spotify track, album, playlist or artist link like any other. The app uses
[spotDL](https://github.com/spotDL/spotify-downloader), which reads the track list and tags from Spotify
and finds each song on YouTube Music. It doesn't need your Spotify account.

- Tracks save as `Artist - Title.mp3`. Albums, playlists and artists save to a folder, with track numbers.
- Format, quality, Embed thumbnail, Cut non-music parts and Skip already downloaded all apply.
  Tags are always written. The other options apply to other links only.
- Now and then YouTube Music has no match, or a different version of a song. Those tracks are listed
  in the job's warning.
- Private playlists can't be read.

spotDL is optional. If it isn't installed, a Spotify link shows an **Install spotDL** button.

## Settings

Open with **Music Downloader → Settings** or ⌘,.

- **General**: save folder and theme (System, Light or Dark).
- **Dependencies**: installed versions, **Check for Updates**, **Update All** or one tool at a time,
  and **Run Setup Again**.
- **Advanced**:
  - **File name template**: how files are named, in [yt-dlp's template format](https://github.com/yt-dlp/yt-dlp#output-template).
    The default is `%(artist,uploader).80B - %(title).140B.%(ext)s`.
  - **Cookies from browser**: lets yt-dlp use your browser's sign-in, for age-restricted or members-only audio.
  - **Reset options** and **Clear download history** (so Skip already downloaded forgets what it saw).

## Troubleshooting

**macOS won't open the app.** Open **System Settings → Privacy & Security**, scroll down and click
**Open Anyway**. Or run this in Terminal:

```bash
xattr -dr com.apple.quarantine "/Applications/Music Downloader.app"
```

**Homebrew didn't finish installing.** Read the last lines in the Terminal window. Close it, then click
**Install Homebrew** again in the app (it's in **Settings → Dependencies** too).

**A YouTube link fails with "Sign in to confirm you're not a bot".** Set **Settings → Advanced → Cookies
from browser** to a browser where you're signed in to YouTube.

**Downloads suddenly stop working.** Sites change often, and yt-dlp is updated to keep up. Click the
orange ⚠︎ icon (or **Settings → Dependencies → Update All**).

**Something else.** Every job has a log with yt-dlp's or spotDL's own output. Open it from the job, and
include it if you [open an issue](https://github.com/Sparktion/musicdownloader/issues).
