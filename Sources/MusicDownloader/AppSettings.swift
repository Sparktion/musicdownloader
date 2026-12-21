import AppKit
import Foundation

/// UserDefaults keys. Views read these with @AppStorage; the downloader reads UserDefaults directly.
enum Keys {
    static let onboardingDone = "onboardingDone"
    static let saveFolder = "saveFolder"
    static let theme = "theme"
    static let audioFormat = "audioFormat"
    static let audioQuality = "audioQuality"
    static let filenameTemplate = "filenameTemplate"
    static let cookiesBrowser = "cookiesBrowser"
    static let settingsTab = "settingsTab"

    static let embedMetadata = "opt.embedMetadata"
    static let embedThumbnail = "opt.embedThumbnail"
    static let squareArt = "opt.squareArt"
    static let parseArtistTitle = "opt.parseArtistTitle"
    static let playlist = "opt.playlist"
    static let embedChapters = "opt.embedChapters"
    static let splitChapters = "opt.splitChapters"
    static let sponsorBlock = "opt.sponsorBlock"
    static let useArchive = "opt.useArchive"
}

enum AppDefaults {
    static let defaultFolder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Music/musicdownloader").path
    /// Fields are capped in bytes (".80B") so long titles stay under macOS's 255-byte file name limit.
    static let filenameTemplate = "%(artist,uploader).80B - %(title).140B.%(ext)s"
    /// The default before byte caps were added; replaced on launch if it was saved unchanged.
    private static let oldFilenameTemplate = "%(artist,uploader)s - %(title)s.%(ext)s"

    static let options: [String: Bool] = [
        Keys.embedMetadata: true,
        Keys.embedThumbnail: true,
        Keys.squareArt: true,
        Keys.parseArtistTitle: false,
        Keys.playlist: false,
        Keys.embedChapters: false,
        Keys.splitChapters: false,
        Keys.sponsorBlock: false,
        Keys.useArchive: true,
    ]

    static func register() {
        var values: [String: Any] = options
        values[Keys.saveFolder] = defaultFolder
        values[Keys.theme] = Theme.system.rawValue
        values[Keys.audioFormat] = AudioFormat.mp3.rawValue
        values[Keys.audioQuality] = AudioQuality.best.rawValue
        values[Keys.filenameTemplate] = filenameTemplate
        values[Keys.cookiesBrowser] = CookieBrowser.none.rawValue
        UserDefaults.standard.register(defaults: values)
        if UserDefaults.standard.string(forKey: Keys.filenameTemplate) == oldFilenameTemplate {
            UserDefaults.standard.removeObject(forKey: Keys.filenameTemplate)
        }
    }

    static func resetDownloadOptions() {
        let keys = Array(options.keys) + [Keys.audioFormat, Keys.audioQuality, Keys.filenameTemplate, Keys.cookiesBrowser]
        keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
    }

    /// ~/Library/Application Support/MusicDownloader
    static var supportFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("MusicDownloader", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var archiveFile: URL { supportFolder.appendingPathComponent("archive.txt") }
    /// spotDL keeps its own list of downloaded Spotify tracks.
    static var spotifyArchiveFile: URL { supportFolder.appendingPathComponent("spotify-archive.txt") }

    static func clearDownloadHistory() {
        try? FileManager.default.removeItem(at: archiveFile)
        try? FileManager.default.removeItem(at: spotifyArchiveFile)
    }

    private static let cropScript = """
    #!/bin/sh
    # Written by Music Downloader. Crops a cover image to a centered square, in place.
    # Usage: crop-cover.sh <ffmpeg> <image>. Always exits 0 so a cover problem never fails a download.
    FFMPEG="$1"
    IMG="$2"
    [ -f "$IMG" ] || exit 0
    EXT="${IMG##*.}"
    TMP="${IMG%.*}.square.$EXT"
    QUALITY=""
    case "$EXT" in jpg|jpeg|JPG|JPEG) QUALITY="-q:v 2" ;; esac
    "$FFMPEG" -v error -y -i "$IMG" -vf "crop='min(iw,ih)':'min(iw,ih)'" $QUALITY "$TMP" && mv -f "$TMP" "$IMG"
    rm -f "$TMP"
    exit 0

    """

    /// Writes the cover-cropping helper and returns its path.
    static func installCropScript() -> String? {
        let url = supportFolder.appendingPathComponent("crop-cover.sh")
        if (try? String(contentsOf: url, encoding: .utf8)) != cropScript {
            do {
                try cropScript.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                return nil
            }
        }
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url.path
    }

    /// Removes work folders left behind if the app quit mid-download.
    static func cleanTempFolder() {
        try? FileManager.default.removeItem(at: supportFolder.appendingPathComponent("tmp"))
    }
}

enum AudioFormat: String, CaseIterable, Identifiable {
    case mp3, m4a, opus, flac, wav, best
    var id: String { rawValue }
    var label: String {
        switch self {
        case .mp3: "MP3"
        case .m4a: "M4A (AAC)"
        case .opus: "Opus"
        case .flac: "FLAC (lossless)"
        case .wav: "WAV (lossless)"
        case .best: "Original (no re-encode)"
        }
    }
    /// Lossless and "original" ignore the bitrate setting.
    var usesQuality: Bool { self == .mp3 || self == .m4a || self == .opus }
    /// yt-dlp can't embed cover art in WAV.
    var supportsThumbnail: Bool { self != .wav }
}

enum AudioQuality: String, CaseIterable, Identifiable {
    case best = "0", k320 = "320K", k256 = "256K", k192 = "192K", k128 = "128K"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .best: "Best (VBR)"
        case .k320: "320 kbps"
        case .k256: "256 kbps"
        case .k192: "192 kbps"
        case .k128: "128 kbps"
        }
    }
}

enum Theme: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    @MainActor
    func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

enum CookieBrowser: String, CaseIterable, Identifiable {
    case none, safari, chrome, firefox, brave, edge
    var id: String { rawValue }
    var label: String { self == .none ? "Don't use cookies" : rawValue.capitalized }
}

/// A yes/no download option shown as a toggle.
struct DownloadOption: Identifiable {
    let key: String
    let title: String
    let help: String
    var requires: String? = nil
    var id: String { key }

    static let all: [DownloadOption] = [
        DownloadOption(key: Keys.embedMetadata, title: "Embed metadata",
                       help: "--embed-metadata: write title, artist, album and date tags into the file."),
        DownloadOption(key: Keys.embedThumbnail, title: "Embed thumbnail",
                       help: "--embed-thumbnail: use the video thumbnail as cover art. Spotify links get the album cover."),
        DownloadOption(key: Keys.squareArt, title: "Square album art",
                       help: "Crop the thumbnail to a square so it looks like album art.",
                       requires: Keys.embedThumbnail),
        DownloadOption(key: Keys.parseArtistTitle, title: "Split \"Artist - Title\"",
                       help: "--parse-metadata: when a video is titled \"Artist - Song\", tag artist and title separately."),
        DownloadOption(key: Keys.playlist, title: "Download whole playlist",
                       help: "--yes-playlist: download every track of a playlist link into its own folder. Off downloads just the one video when a link points at a video inside a playlist. Links to a whole playlist, and Spotify albums and playlists, always download every track."),
        DownloadOption(key: Keys.embedChapters, title: "Embed chapters",
                       help: "--embed-chapters: keep chapter markers in the file."),
        DownloadOption(key: Keys.splitChapters, title: "Split by chapters",
                       help: "--split-chapters: also save each chapter as its own track. Handy for full albums uploaded as one video."),
        DownloadOption(key: Keys.sponsorBlock, title: "Cut non-music parts",
                       help: "--sponsorblock-remove music_offtopic: remove talking and intros from music videos (uses SponsorBlock data)."),
        DownloadOption(key: Keys.useArchive, title: "Skip already downloaded",
                       help: "--download-archive: remember what you've downloaded and skip it next time."),
    ]
}

enum FileHelpers {
    @MainActor
    static func chooseFolder(startingAt path: String) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.directoryURL = URL(fileURLWithPath: path)
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    static func reveal(_ path: String) {
        let url = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: path) {
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
            if isDir.boolValue {
                NSWorkspace.shared.open(url)
            } else {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        } else {
            NSWorkspace.shared.open(url.deletingLastPathComponent())
        }
    }

    static func displayPath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}
