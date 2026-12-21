# Development

## Build

You need macOS 14 or later and Swift 5.9 or later. The Command Line Tools are enough
(`xcode-select --install`); full Xcode isn't needed.

```bash
git clone https://github.com/Sparktion/musicdownloader.git
cd musicdownloader
scripts/build-app.sh --install
```

`scripts/build-app.sh` builds a universal app (Apple silicon and Intel) into `dist/Music Downloader.app`.

- `--install` copies it to `~/Applications`.
- `--zip` also makes `dist/Music-Downloader-<version>.zip` for a release.
- `--dmg` also makes `dist/Music-Downloader-<version>.dmg`, a disk image with the app and a link to
  Applications.

For a quick run during development, use `swift run`.

The app is signed ad hoc, not with an Apple Developer ID, so it isn't notarized. Anyone who downloads
it has to allow it once in System Settings, as the README explains.

## Releases

The version is `CFBundleShortVersionString` in `Resources/Info.plist`. Pushing a tag that starts with
`v` runs [the release workflow](../.github/workflows/release.yml), which builds the zip and DMG and
publishes a GitHub release with both:

```bash
git tag v1.0.0
git push origin v1.0.0
```

## Previewing setup states

Two environment values change what the app reports, without changing anything on the Mac:

```bash
MUSICDOWNLOADER_SIMULATE=fresh-mac "dist/Music Downloader.app/Contents/MacOS/MusicDownloader"
```

- `fresh-mac`: every tool, Homebrew included, shows as missing, as on a new Mac.
- `updates`: every installed tool shows an update.

## How it works

- **Tools** are found in Homebrew's folders (`/opt/homebrew`, `/usr/local`), `~/.local/bin` and pipx's
  folders, since apps opened from Finder don't get the shell's `PATH`.
- **Installs and updates** go through Homebrew: `brew install yt-dlp ffmpeg deno pipx`, then
  `pipx install spotdl`. Updates use `brew upgrade` and `pipx upgrade spotdl`, and also update the copy
  of yt-dlp inside spotDL. A tool that wasn't installed by Homebrew is updated with `yt-dlp -U`.
- **Update checks** use `brew outdated --json=v2` and PyPI for spotDL, once at launch in the background.
- **Downloads** run yt-dlp in the save folder with `-P .`, so names with `$` aren't expanded. Partial
  files go to a temporary folder, so a cancelled download leaves nothing behind.
- **Spotify links** run `spotdl download` into a per-job staging folder that's moved into the save
  folder at the end; cancelled jobs keep only finished tracks.

## Project layout

```
Sources/MusicDownloader/
  MusicDownloaderApp.swift   App, windows, theme, quit handling
  AppSettings.swift          Settings keys, defaults, formats, option list
  Dependencies.swift         Finding, installing and updating the tools
  Downloader.swift           yt-dlp and spotDL arguments, the queue, progress parsing
  ProcessRunner.swift        Runs command-line tools and streams their output
  Views/                     Setup, main window, Settings, shared rows
Resources/                   Info.plist, app icon
scripts/build-app.sh         Builds and packages the app
scripts/make-icon.swift      Draws the icon (swift scripts/make-icon.swift)
.github/workflows/           Release workflow
docs/                        User guide and these notes
```
