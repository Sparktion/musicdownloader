import Foundation

/// Builds the yt-dlp command line from the saved settings.
/// yt-dlp runs inside the save folder and is given `-P .`: it expands `$VARS` and `~` in
/// paths it is given, so a folder with `$` in its name would otherwise go to the wrong place.
enum DownloadArguments {
    static let progressTag = "[MD]"
    static let postprocessTag = "[MDPP]"
    static let titleTag = "[MDTITLE]"
    static let fileTag = "[MDFILE]"

    static func build(url: String, ffmpegPath: String, tempFolder: String, defaults d: UserDefaults = .standard) -> [String] {
        let format = AudioFormat(rawValue: d.string(forKey: Keys.audioFormat) ?? "") ?? .mp3
        let quality = d.string(forKey: Keys.audioQuality) ?? AudioQuality.best.rawValue
        var template = (d.string(forKey: Keys.filenameTemplate) ?? "").trimmingCharacters(in: .whitespaces)
        if template.isEmpty { template = AppDefaults.filenameTemplate }
        let cookies = CookieBrowser(rawValue: d.string(forKey: Keys.cookiesBrowser) ?? "") ?? .none
        func on(_ key: String) -> Bool { d.bool(forKey: key) }

        var args: [String] = [
            "-x",
            "--audio-format", format.rawValue,
            "--ffmpeg-location", ffmpegPath,
            "-P", ".",
            // Work files go here; only finished files are moved into the save folder.
            "-P", "temp:\(tempFolder)",
            "-o", template,
            "--no-mtime",
            "--newline",
            "--progress",
            "--progress-template", "download:\(progressTag) %(progress._percent_str)s|%(progress._speed_str)s|%(progress._eta_str)s",
            "--progress-template", "postprocess:\(postprocessTag) %(progress.postprocessor)s",
            "--print", "before_dl:\(titleTag) %(title)s",
            "--print", "after_move:\(fileTag) %(filepath)s",
            "--no-quiet",
        ]
        if format.usesQuality {
            args += ["--audio-quality", quality]
        }
        if on(Keys.embedMetadata) {
            args.append("--embed-metadata")
        }
        if on(Keys.embedThumbnail) && format.supportsThumbnail {
            args += ["--embed-thumbnail", "--convert-thumbnails", "jpg"]
            if on(Keys.squareArt), let script = AppDefaults.installCropScript() {
                // Crop the cover right after yt-dlp saves it, before anything converts or embeds it.
                // (A crop passed to yt-dlp's thumbnail converter is skipped when the cover is already JPEG.)
                args += ["--exec", "before_dl:'\(script)' '\(ffmpegPath)' %(thumbnails.-1.filepath)q"]
            }
        }
        if on(Keys.parseArtistTitle) {
            args += ["--parse-metadata", "title:%(artist)s - %(title)s"]
        }
        // Tracks from a playlist go in a folder named after it, numbered in playlist order.
        // A single video has no playlist_title, so "." keeps it in the save folder itself.
        // (The folder can't come from a field value: yt-dlp replaces "/" inside fields.)
        // Always set, because a link that is only a playlist downloads every track even
        // with --no-playlist; those tracks should still get their own folder.
        args += ["-o", "%(playlist_title|.).120B/%(playlist_index&{:02d} - |)s\(template)"]
        if on(Keys.playlist) {
            args += [
                "--yes-playlist",
                // Fill album and track number from the playlist when the site doesn't provide them,
                // so music players keep the playlist together and in order.
                "--parse-metadata", "%(album,playlist_title|)s:%(album)s",
                "--parse-metadata", "%(track_number,playlist_index|)s:%(track_number)s",
            ]
        } else {
            args.append("--no-playlist")
        }
        if on(Keys.embedChapters) {
            args.append("--embed-chapters")
        }
        if on(Keys.splitChapters) {
            args += ["--split-chapters", "-o", "chapter:%(title).120B/%(section_number)02d - %(section_title).120B.%(ext)s"]
        }
        if on(Keys.sponsorBlock) {
            args += ["--sponsorblock-remove", "music_offtopic"]
        }
        if on(Keys.useArchive) {
            args += ["--download-archive", AppDefaults.archiveFile.path]
        }
        if cookies != .none {
            args += ["--cookies-from-browser", cookies.rawValue]
        }
        args += ["--", url]
        return args
    }
}

/// Spotify links go to spotDL: it reads the track list and tags from Spotify (no account
/// needed) and downloads the matching audio from YouTube Music.
enum SpotifyLink {
    static func isSpotify(_ url: String) -> Bool {
        guard let host = URL(string: url)?.host?.lowercased() else { return false }
        return host == "spotify.com" || host.hasSuffix(".spotify.com")
    }

    /// `spotify:track:ID` (or the older `spotify:user:NAME:playlist:ID`) → an open.spotify.com link.
    static func fromURI(_ uri: String) -> String? {
        let parts = uri.split(separator: ":").map(String.init)
        guard parts.count >= 3, let id = parts.last, let kind = parts.dropLast().last,
              ["track", "album", "playlist", "artist"].contains(kind.lowercased()), !id.isEmpty else { return nil }
        return "https://open.spotify.com/\(kind.lowercased())/\(id)"
    }

    /// Drops locale folders and tracking parameters:
    /// open.spotify.com/intl-de/track/ID?si=… → open.spotify.com/track/ID
    static func clean(_ url: String) -> String {
        guard var parts = URLComponents(string: url) else { return url }
        let segments = parts.path.split(separator: "/").filter { !$0.lowercased().hasPrefix("intl-") }
        parts.path = "/" + segments.joined(separator: "/")
        parts.query = nil
        parts.fragment = nil
        return parts.string ?? url
    }

    /// "track", "album", "playlist" or "artist".
    static func kind(_ url: String) -> String {
        URL(string: url)?.pathComponents.dropFirst().first?.lowercased() ?? ""
    }
}

/// Builds the spotDL command line from the saved settings.
enum SpotifyArguments {
    /// spotDL wraps its output to the terminal width; a wide "terminal" keeps each message on one line.
    static let environment = ["COLUMNS": "1000"]

    static func build(url: String, ffmpegPath: String, outputFolder: String, defaults d: UserDefaults = .standard) -> [String] {
        let format = AudioFormat(rawValue: d.string(forKey: Keys.audioFormat) ?? "") ?? .mp3
        let quality = AudioQuality(rawValue: d.string(forKey: Keys.audioQuality) ?? "") ?? .best
        func on(_ key: String) -> Bool { d.bool(forKey: key) }

        let name = "{artist} - {title}.{output-ext}"
        // Lists go in their own folder, numbered in order, like yt-dlp playlists.
        // spotDL only fills {list-position} for playlists; albums use the track number.
        let template = switch SpotifyLink.kind(url) {
        case "playlist": "{list-name}/{list-position} - \(name)"
        case "album": "{list-name}/{track-number} - \(name)"
        case "artist": "{album-artist}/{album}/{track-number} - \(name)"
        default: name
        }
        var args: [String] = [
            "download", url,
            // spotDL has no "keep the original" format; Opus without re-encoding is the closest.
            "--format", format == .best ? "opus" : format.rawValue,
            "--ffmpeg", ffmpegPath,
            "--output", (outputFolder as NSString).appendingPathComponent(template),
            "--simple-tui",
            "--print-errors",
            "--max-filename-length", "150",
        ]
        switch format {
        case .best: args += ["--bitrate", "disable"]
        case .mp3, .m4a, .opus: args += ["--bitrate", quality == .best ? "auto" : quality.rawValue.lowercased()]
        case .flac, .wav: break
        }
        // spotDL always writes tags. It embeds Spotify's album cover, which is already square.
        if !on(Keys.embedThumbnail) || !format.supportsThumbnail {
            args.append("--skip-album-art")
        }
        if on(Keys.sponsorBlock) {
            args.append("--sponsor-block")
        }
        if on(Keys.useArchive) {
            args += ["--archive", AppDefaults.spotifyArchiveFile.path]
        }
        return args
    }
}

@MainActor
final class DownloadJob: ObservableObject, Identifiable {
    enum Status: Equatable {
        case queued, running, converting, finished, skipped, failed(String), cancelled
        /// Some tracks of a playlist saved, some failed.
        case partial(String)
    }

    let id = UUID()
    let url: String
    let isSpotify: Bool
    @Published var title: String?
    @Published var status: Status = .queued
    @Published var progress: Double = 0
    @Published var detail = "Waiting…"
    @Published var files: [String] = []
    @Published var log: [String] = []
    /// "3 of 10" while downloading a playlist.
    @Published var currentItem: String?
    /// Title of the track being downloaded right now (differs from `title` for playlists).
    @Published var currentTitle: String?

    var handle: RunningProcess?
    var cancelRequested = false
    var skippedCount = 0
    var lastError: String?
    var errorCount = 0
    /// Spotify lists: tracks in the list and tracks finished so far.
    var totalItems = 0
    var completedItems = 0

    init(url: String) {
        self.url = url
        self.isSpotify = SpotifyLink.isSpotify(url)
    }

    var isPartial: Bool {
        if case .partial = status { return true }
        return false
    }

    var isFailed: Bool {
        if case .failed = status { return true }
        return false
    }

    var isActive: Bool { status == .queued || status == .running || status == .converting }

    func appendLog(_ line: String) {
        log.append(line)
        if log.count > 400 { log.removeFirst(log.count - 400) }
    }
}

/// Runs download jobs one at a time.
@MainActor
final class DownloadQueue: ObservableObject {
    struct AddResult {
        var added = 0
        /// Links already waiting or downloading.
        var duplicates = 0
        /// Words that weren't links.
        var invalid: [String] = []
    }

    @Published private(set) var jobs: [DownloadJob] = []
    private let deps: Dependencies
    private var isProcessing = false

    init(deps: Dependencies) {
        self.deps = deps
    }

    var hasActiveJobs: Bool { jobs.contains { $0.isActive } }

    /// Adds every link found in `text` (one or more, separated by spaces or new lines).
    @discardableResult
    func add(_ text: String) -> AddResult {
        var result = AddResult()
        let words = text
            .components(separatedBy: .whitespacesAndNewlines)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "<>\"'()[],;")) }
            .filter { !$0.isEmpty }
        for word in words {
            guard let link = Self.link(from: word) else {
                result.invalid.append(word)
                continue
            }
            if jobs.contains(where: { $0.isActive && $0.url == link }) {
                result.duplicates += 1
                continue
            }
            jobs.append(DownloadJob(url: link))
            result.added += 1
        }
        if result.added > 0 {
            Task { await processQueue() }
        }
        return result
    }

    /// A downloadable web link for `word`, or nil if it isn't one.
    /// Accepts links without "https://" and Spotify `spotify:` URIs.
    static func link(from word: String) -> String? {
        if word.lowercased().hasPrefix("spotify:") {
            return SpotifyLink.fromURI(word)
        }
        let candidate = word.contains("://") ? word : "https://" + word
        guard let parts = URLComponents(string: candidate),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = parts.host, host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".")
        else { return nil }
        return SpotifyLink.isSpotify(candidate) ? SpotifyLink.clean(candidate) : candidate
    }

    func cancel(_ job: DownloadJob) {
        defer { objectWillChange.send() }
        job.cancelRequested = true
        if job.status == .queued {
            job.status = .cancelled
            job.detail = "Cancelled"
        } else {
            // spotDL finishes its current step before it exits, which can take a few seconds.
            job.detail = "Stopping…"
            job.handle?.cancel()
        }
    }

    func cancelAll() {
        jobs.filter(\.isActive).forEach(cancel)
    }

    func retry(_ job: DownloadJob) {
        guard let index = jobs.firstIndex(where: { $0.id == job.id }) else { return }
        jobs[index] = DownloadJob(url: job.url)
        Task { await processQueue() }
    }

    func remove(_ job: DownloadJob) {
        if job.isActive { cancel(job) }
        jobs.removeAll { $0.id == job.id }
    }

    func clearFinished() {
        jobs.removeAll { !$0.isActive }
    }

    private func processQueue() async {
        guard !isProcessing else { return }
        isProcessing = true
        defer { isProcessing = false }
        while let job = jobs.first(where: { $0.status == .queued }) {
            await run(job)
        }
    }

    private func fail(_ job: DownloadJob, _ message: String) {
        job.status = .failed(message)
        job.detail = ""
        objectWillChange.send()
    }

    private func run(_ job: DownloadJob) async {
        let tool: Tool = job.isSpotify ? .spotdl : .ytdlp
        guard let ffmpeg = deps.paths[.ffmpeg] else {
            return fail(job, "ffmpeg is missing. Open Settings → Dependencies to install it.")
        }
        guard let executable = deps.paths[tool] else {
            return fail(job, job.isSpotify
                ? "Spotify links need spotDL, which isn't installed yet. Click Install spotDL, or install it in Settings → Dependencies."
                : "yt-dlp is missing. Open Settings → Dependencies to install it.")
        }
        let folder = UserDefaults.standard.string(forKey: Keys.saveFolder) ?? AppDefaults.defaultFolder
        do {
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        } catch {
            return fail(job, "Can't save to \(FileHelpers.displayPath(folder)): \(error.localizedDescription) Choose another save folder.")
        }
        guard FileManager.default.isWritableFile(atPath: folder) else {
            return fail(job, "Can't save to \(FileHelpers.displayPath(folder)): you don't have permission to write there. Choose another save folder.")
        }

        job.status = .running
        job.detail = "Starting…"
        let tempFolder = AppDefaults.supportFolder.appendingPathComponent("tmp/\(job.id.uuidString)").path
        // spotDL has no separate work folder, so it saves into this staging folder and
        // finished files are moved into the save folder once it exits.
        let staging = (tempFolder as NSString).appendingPathComponent("out")
        try? FileManager.default.createDirectory(atPath: staging, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(atPath: tempFolder)
            objectWillChange.send()
        }

        let args: [String]
        let environment: [String: String]
        if job.isSpotify {
            args = SpotifyArguments.build(url: job.url, ffmpegPath: ffmpeg, outputFolder: staging)
            environment = SpotifyArguments.environment
            job.detail = "Reading the Spotify link…"
        } else {
            args = DownloadArguments.build(url: job.url, ffmpegPath: ffmpeg, tempFolder: tempFolder)
            environment = [:]
        }
        job.appendLog("$ \(tool.command) " + args.map { $0.contains(" ") ? "'\($0)'" : $0 }.joined(separator: " "))

        let status = await ProcessRunner.run(
            executable, args, extraEnvironment: environment, currentDirectory: folder,
            onStart: { job.handle = $0 }
        ) { line in
            if job.isSpotify { Self.handleSpotify(line, for: job) } else { Self.handle(line, for: job) }
        }
        job.handle = nil

        if job.isSpotify {
            // After a cancel, keep the tracks spotDL had finished and drop half-written ones.
            if job.cancelRequested { await Self.removeUnfinished(in: staging, ffmpeg: ffmpeg) }
            job.files = Self.moveFinished(from: staging, to: folder)
        }
        finish(job, status: status, toolName: tool.name)
    }

    /// Resolves once nothing is downloading (used when quitting), or after `timeout` seconds.
    func waitUntilIdle(timeout: Double) async {
        let deadline = Date().addingTimeInterval(timeout)
        while isProcessing && Date() < deadline {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    private func finish(_ job: DownloadJob, status: Int32, toolName: String) {
        let failedSome = status != 0 || job.errorCount > 0
        if job.cancelRequested {
            job.status = .cancelled
            job.detail = job.files.isEmpty ? "Cancelled"
                : "Cancelled · kept \(job.files.count) finished track\(job.files.count == 1 ? "" : "s")"
        } else if !job.files.isEmpty && failedSome {
            // A playlist where some tracks failed: yt-dlp keeps going and exits non-zero at the end;
            // spotDL exits 0 but lists the failures.
            job.progress = 1
            let failed = max(job.errorCount, 1)
            job.status = .partial("\(failed) couldn't be downloaded: \(Self.friendly(job.lastError, job: job) ?? "see the log.")")
            job.detail = "Saved \(job.files.count) file\(job.files.count == 1 ? "" : "s")"
        } else if !failedSome {
            job.progress = 1
            // spotDL prints nothing for tracks already in its archive, so no files means all skipped.
            if job.files.isEmpty && (job.skippedCount > 0 || job.isSpotify) {
                job.status = .skipped
                job.detail = "Already downloaded. Skipped."
            } else {
                job.status = .finished
                job.detail = job.files.count > 1 ? "Saved \(job.files.count) files" : "Saved"
            }
        } else {
            let message = Self.friendly(job.lastError, job: job)
                ?? "\(toolName) stopped with code \(status). Open the log for details."
            job.status = .failed(message)
            job.detail = ""
        }
    }

    /// Deletes staged files spotDL hadn't finished. It writes the album tag in its last step,
    /// so a file without one was still being converted or tagged.
    private static func removeUnfinished(in staging: String, ffmpeg: String) async {
        let fm = FileManager.default
        let ffprobe = ((ffmpeg as NSString).deletingLastPathComponent as NSString).appendingPathComponent("ffprobe")
        guard let items = fm.enumerator(atPath: staging) else { return }
        let files = items.compactMap { $0 as? String }
            .map { (staging as NSString).appendingPathComponent($0) }
            .filter { var dir: ObjCBool = false; return fm.fileExists(atPath: $0, isDirectory: &dir) && !dir.boolValue }
        for file in files {
            var complete = false
            if fm.isExecutableFile(atPath: ffprobe) {
                let (status, album) = await ProcessRunner.output(
                    ffprobe, ["-v", "error", "-show_entries", "format_tags=album:stream_tags=album",
                              "-of", "default=nw=1:nk=1", file], includeStderr: false)
                complete = status == 0 && !album.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            if !complete { try? fm.removeItem(atPath: file) }
        }
    }

    /// Moves everything spotDL finished from the staging folder into the save folder,
    /// keeping sub-folders, and returns the new paths.
    nonisolated static func moveFinished(from staging: String, to folder: String) -> [String] {
        let fm = FileManager.default
        let base = URL(fileURLWithPath: staging).standardizedFileURL
        guard let items = fm.enumerator(at: base, includingPropertiesForKeys: [.isRegularFileKey],
                                        options: [.skipsHiddenFiles]) else { return [] }
        var moved: [String] = []
        for case let url as URL in items {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            let relative = String(url.standardizedFileURL.path.dropFirst(base.path.count + 1))
            let destination = URL(fileURLWithPath: folder).appendingPathComponent(relative)
            do {
                try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
                try fm.moveItem(at: url, to: destination)
                moved.append(destination.path)
            } catch {
                continue
            }
        }
        return moved.sorted()
    }

    /// Turns error text into something clearer for common cases.
    private static func friendly(_ error: String?, job: DownloadJob) -> String? {
        guard let error else { return nil }
        if job.isSpotify {
            if error.hasPrefix("No results found for song:") {
                let song = error.dropFirst("No results found for song:".count).trimmingCharacters(in: .whitespaces)
                return "No match on YouTube Music for \"\(song)\"."
            }
            if error.contains("YT-DLP download error") {
                return "YouTube Music wouldn't give the audio for a matched song (it may be unavailable in your region). Retry later, or find the song on YouTube and paste that link."
            }
            if error.localizedCaseInsensitiveContains("rate") && error.localizedCaseInsensitiveContains("limit") {
                return "Spotify is limiting requests right now. Wait a few minutes and try again."
            }
            if job.files.isEmpty && job.totalItems == 0 && job.title == nil {
                return "spotDL couldn't read this Spotify link. Check that it's a public track, album or playlist (private playlists can't be read). (\(error))"
            }
            return error
        }
        if error.contains("DRM") {
            return "This is DRM-protected, so yt-dlp can't download it. (\(error))"
        }
        if error.contains("Operation not permitted") && error.localizedCaseInsensitiveContains("cookies") {
            return "macOS blocked reading Safari's cookies. Give Music Downloader Full Disk Access in System Settings → Privacy & Security, or pick another browser in Settings → Advanced."
        }
        if error.contains("Sign in to confirm") {
            return "YouTube wants a sign-in to confirm you're not a bot. In Settings → Advanced, choose a browser where you're signed in to YouTube. (\(error))"
        }
        return error
    }

    // MARK: - yt-dlp output

    private static let itemPattern = try! NSRegularExpression(pattern: #"Downloading (?:item|video) (\d+) of (\d+)"#)

    private static func handle(_ line: String, for job: DownloadJob) {
        if line.hasPrefix(DownloadArguments.progressTag) {
            let parts = line.dropFirst(DownloadArguments.progressTag.count).split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            let percentText = parts.first?.filter { $0.isNumber || $0 == "." } ?? ""
            if let percent = Double(percentText) {
                job.progress = min(percent / 100, 1)
            }
            job.status = .running
            let speed = parts.count > 1 ? parts[1] : ""
            let eta = parts.count > 2 ? parts[2] : ""
            var pieces = ["Downloading"]
            if !speed.isEmpty && speed != "Unknown B/s" && speed != "NA" { pieces.append(speed) }
            if !eta.isEmpty && eta != "Unknown" && eta != "NA" { pieces.append("\(eta) left") }
            job.detail = itemPrefix(job) + pieces.joined(separator: " · ")
            return
        }

        job.appendLog(line)

        if line.hasPrefix(DownloadArguments.postprocessTag) {
            let name = line.dropFirst(DownloadArguments.postprocessTag.count).trimmingCharacters(in: .whitespaces)
            job.status = .converting
            job.detail = itemPrefix(job) + Self.describe(postprocessor: name)
        } else if line.hasPrefix(DownloadArguments.titleTag) {
            let title = line.dropFirst(DownloadArguments.titleTag.count).trimmingCharacters(in: .whitespaces)
            if job.title == nil { job.title = title }
            job.currentTitle = title
        } else if line.hasPrefix(DownloadArguments.fileTag) {
            let path = line.dropFirst(DownloadArguments.fileTag.count).trimmingCharacters(in: .whitespaces)
            if !path.isEmpty { job.files.append(path) }
        } else if line.hasPrefix("[ExtractAudio]") && job.status != .converting {
            job.status = .converting
            job.detail = itemPrefix(job) + "Converting audio…"
        } else if line.contains("has already been recorded in the archive") {
            job.skippedCount += 1
        } else if line.hasPrefix("ERROR:") {
            job.lastError = String(line.dropFirst("ERROR:".count)).trimmingCharacters(in: .whitespaces)
            job.errorCount += 1
        } else if let match = itemPattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let current = Range(match.range(at: 1), in: line), let total = Range(match.range(at: 2), in: line) {
            job.currentItem = "\(line[current]) of \(line[total])"
        } else if line.hasPrefix("[download] Downloading playlist:") {
            job.title = line.replacingOccurrences(of: "[download] Downloading playlist:", with: "").trimmingCharacters(in: .whitespaces)
        }
    }

    private static func describe(postprocessor name: String) -> String {
        switch name {
        case "ExtractAudio": "Converting audio…"
        case "EmbedThumbnail", "ThumbnailsConvertor": "Adding cover art…"
        case "FFmpegMetadata", "Metadata", "MetadataParser", "MetadataFromField": "Writing tags…"
        case "SponsorBlock", "ModifyChapters": "Cutting non-music parts…"
        case "FFmpegSplitChapters": "Splitting chapters…"
        default: "Finishing…"
        }
    }

    private static func itemPrefix(_ job: DownloadJob) -> String {
        guard let item = job.currentItem else { return "" }
        return "Track \(item) · "
    }

    // MARK: - spotDL output

    private static let spotifyFound = try! NSRegularExpression(pattern: #"^Found (\d+) songs? in (.+) \(([^()]+)\)$"#)
    private static let spotifyStep = try! NSRegularExpression(
        pattern: #"^(.+): (Searching for song|Getting audio meta|Downloading|Embedding metadata|Done)$"#)
    private static let spotifyCount = try! NSRegularExpression(pattern: #"^(\d+)/(\d+) complete$"#)
    /// Error lines. With --print-errors spotDL ends with one "<track link> - Error: message" line per failed track.
    private static let spotifyError = try! NSRegularExpression(
        pattern: #"^(?:(https?://\S+) - )?([A-Za-z.]*(?:Error|Exception)): (.+)$"#)

    private static func groups(_ regex: NSRegularExpression, _ line: String) -> [String]? {
        guard let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { return nil }
        return (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: line).map { String(line[$0]) } ?? ""
        }
    }

    private static func handleSpotify(_ rawLine: String, for job: DownloadJob) {
        // spotDL pads lines with spaces to the terminal width.
        let line = rawLine.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return }
        job.appendLog(line)

        if let g = groups(spotifyCount, line) {
            job.completedItems = Int(g[1]) ?? 0
            job.totalItems = Int(g[2]) ?? job.totalItems
            if job.totalItems > 0 { job.progress = Double(job.completedItems) / Double(job.totalItems) }
            job.currentItem = "\(job.completedItems) of \(job.totalItems)"
        } else if job.cancelRequested {
            return
        } else if let g = groups(spotifyStep, line) {
            let song = g[1]
            if job.title == nil { job.title = song }
            job.currentTitle = song
            job.status = .running
            let (text, stepProgress): (String, Double) = switch g[2] {
            case "Searching for song": ("Finding it on YouTube Music…", 0.1)
            case "Getting audio meta": ("Found a match…", 0.25)
            case "Downloading": ("Downloading…", 0.5)
            case "Embedding metadata": ("Adding tags and cover art…", 0.9)
            default: ("Done", 1)
            }
            if job.totalItems > 1 {
                job.detail = "\(job.completedItems) of \(job.totalItems) done · \(song): \(text)"
            } else {
                job.progress = max(job.progress, stepProgress)
                job.detail = text
            }
        } else if let g = groups(spotifyFound, line) {
            let count = Int(g[1]) ?? 0
            job.title = g[2]
            job.totalItems = count
            job.currentItem = "0 of \(count)"
            job.detail = count == 1 ? "1 song" : "\(count) songs"
            if count == 0 {
                job.lastError = "Spotify returned no songs for this link."
                job.errorCount += 1
            }
        } else if let g = groups(spotifyError, line) {
            // "No results found for song: …" reads fine alone; keep the type for anything else.
            job.lastError = g[2] == "LookupError" ? g[3] : "\(g[2]): \(g[3])"
            if !g[1].isEmpty { job.errorCount += 1 }
        }
    }
}
