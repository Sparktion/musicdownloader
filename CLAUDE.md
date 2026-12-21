# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Music Downloader is a native SwiftUI macOS app (macOS 14+) that saves audio from links. It drives
command-line tools: yt-dlp, FFmpeg and deno for most sites, and spotDL for Spotify links. The tools are
installed and updated through Homebrew (spotDL through pipx). The app bundles none of them.

## Commands

```bash
swift build                          # debug build (Command Line Tools are enough; no Xcode needed)
swift run                            # run the debug build
scripts/build-app.sh                 # universal (arm64 + x86_64) release app in dist/Music Downloader.app
scripts/build-app.sh --install       # also copy it to ~/Applications
scripts/build-app.sh --zip           # also make dist/Music-Downloader-<version>.zip
scripts/build-app.sh --dmg           # also make dist/Music-Downloader-<version>.dmg
```

There are no tests or linters. Check changes by building, launching the app and using it. To preview
setup states without changing the Mac, launch the binary with an environment value:

```bash
MUSICDOWNLOADER_SIMULATE=fresh-mac "dist/Music Downloader.app/Contents/MacOS/MusicDownloader"   # every tool missing
MUSICDOWNLOADER_SIMULATE=updates   "dist/Music Downloader.app/Contents/MacOS/MusicDownloader"   # every tool has an update
```

## Releases

The version is `CFBundleShortVersionString` in `Resources/Info.plist`. Pushing a `v*` tag runs
`.github/workflows/release.yml`, which runs `scripts/build-app.sh --zip --dmg` on a GitHub macOS runner and
publishes a GitHub release. The app is signed ad hoc and not notarized.

Keep `scripts/build-app.sh` pure ASCII and write variables as `${VAR}`: CI runs it in the C locale,
where bash read a `…` after `$APP` as part of the variable name and failed under `set -u`.

## Build constraint: `@ViewState`, not `@State`

With only the Command Line Tools, the `@State` macro fails to build on newer SDKs. Views use
`typealias ViewState<Value> = SwiftUI.State<Value>` (in `Views/Shared.swift`) and write `@ViewState`.
Do the same in new views.

## Architecture

The app has two `ObservableObject`s, created in `MusicDownloaderApp.swift` and passed to views as
environment objects.

**`Dependencies`** finds, installs and updates the tools.
- Apps opened from Finder don't get the shell's `PATH`. Tools are found through
  `ProcessRunner.toolDirectories` (Homebrew prefixes, `~/.local/bin`, …) and pipx's venv folders. The
  same directories are prepended to `PATH` for every child process.
- With no Homebrew, `install()` calls `installHomebrew()`. It writes a `.command` script that runs
  Homebrew's official installer in Terminal (it needs the user's password), then polls for `brew` and
  carries on installing.
- `RootView` starts `checkForUpdatesInBackground()` once per launch. `install`, `update` and
  `checkForUpdates` first await that task, because Homebrew allows one command at a time. A non-empty
  `updates` shows `UpdatesBadge` next to the Download button.
- Overlapping `refresh()` calls share one task, so no caller sees a half-filled tool list.

**`DownloadQueue`** (in `Downloader.swift`) runs jobs, one tool process per job. `SpotifyLink`
decides the backend for each link:
- **yt-dlp jobs**, with arguments from `DownloadArguments.build`:
  - The process runs with the save folder as its current directory and `-P .`. An absolute `-P`
    path would have `$` in folder names expanded by yt-dlp.
  - Partial files go to `-P temp:`, so a cancelled job leaves nothing behind.
  - Progress comes from the app's own `--progress-template` lines, parsed in `handle`.
  - The default filename template caps each part in bytes (`.80B`, `.140B`) because
    `--trim-filenames` misses thumbnail files. `AppSettings.register()` migrates the old default.
- **spotDL jobs**, with arguments from `SpotifyArguments.build`:
  - spotDL exits 0 even when some tracks fail. Failures are found by parsing its `--print-errors`
    summary lines and `LookupError` lines in `handleSpotify`.
  - spotDL pads and wraps output to the terminal width, so it gets `COLUMNS=1000`.
  - Output goes to a per-job staging folder under the app's support folder, and is moved into the
    save folder at the end.
  - On cancel, `removeUnfinished` deletes files that have no album tag (checked with ffprobe).
- `finish()` holds the shared rules for the final status: done, partial (orange warning), failed or
  cancelled. `friendly()` turns raw tool errors into user-facing messages.

**`ProcessRunner`** streams stdout and stderr line by line. Cancel sends SIGTERM to the process and
its children, and force-kills them after 10 s: spotDL handles SIGTERM itself and needs about 5 s to
exit.

**Quitting with jobs running**: `AppDelegate` asks first. On Quit it calls `cancelAll`, returns
`.terminateLater`, and waits for the queue to go idle (up to 15 s).

All app data (download archives, temp and staging folders, the Homebrew install script) lives in
`AppDefaults.supportFolder`: `~/Library/Application Support/MusicDownloader`.

## Docs and wording

- `README.md` is for first-time users and kept short. Option details, Spotify notes and
  troubleshooting go in `docs/GUIDE.md`; build and internals go in `docs/DEVELOPMENT.md`.
- The project mirrors yt-dlp's stance on legal matters: docs and UI text don't mention copyright or
  what users may download, and take no position. Dependency licenses are listed neutrally in the
  README, as yt-dlp lists its own. Keep it that way.
