import Foundation

/// Builds the yt-dlp command line from the saved settings.
enum DownloadArguments {
    static let progressTag = "[MD]"
    static let postprocessTag = "[MDPP]"
    static let titleTag = "[MDTITLE]"
    static let fileTag = "[MDFILE]"

    static func build(url: String, ffmpegPath: String, tempFolder: String, defaults d: UserDefaults = .standard) -> [String] {
        let format = AudioFormat(rawValue: d.string(forKey: Keys.audioFormat) ?? "") ?? .mp3
        let quality = d.string(forKey: Keys.audioQuality) ?? AudioQuality.best.rawValue
        let folder = d.string(forKey: Keys.saveFolder) ?? AppDefaults.defaultFolder
        var template = (d.string(forKey: Keys.filenameTemplate) ?? "").trimmingCharacters(in: .whitespaces)
        if template.isEmpty { template = AppDefaults.filenameTemplate }
        let cookies = CookieBrowser(rawValue: d.string(forKey: Keys.cookiesBrowser) ?? "") ?? .none
        func on(_ key: String) -> Bool { d.bool(forKey: key) }

        var args: [String] = [
            "-x",
            "--audio-format", format.rawValue,
            "--ffmpeg-location", ffmpegPath,
            "-P", folder,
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
            if on(Keys.squareArt) {
                args += ["--ppa", "ThumbnailsConvertor+FFmpeg_o:-c:v mjpeg -vf crop=\"'if(gt(ih,iw),iw,ih)':'if(gt(iw,ih),ih,iw)'\""]
            }
        }
        if on(Keys.parseArtistTitle) {
            args += ["--parse-metadata", "title:%(artist)s - %(title)s"]
        }
        if on(Keys.playlist) {
            args += ["--yes-playlist", "-o", "pl_video:%(playlist_title,playlist)s/%(playlist_index)02d - \(template)"]
        } else {
            args.append("--no-playlist")
        }
        if on(Keys.embedChapters) {
            args.append("--embed-chapters")
        }
        if on(Keys.splitChapters) {
            args += ["--split-chapters", "-o", "chapter:%(title)s/%(section_number)02d - %(section_title)s.%(ext)s"]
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

@MainActor
final class DownloadJob: ObservableObject, Identifiable {
    enum Status: Equatable {
        case queued, running, converting, finished, skipped, failed(String), cancelled
    }

    let id = UUID()
    let url: String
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

    init(url: String) {
        self.url = url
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
    @Published private(set) var jobs: [DownloadJob] = []
    private let deps: Dependencies
    private var isProcessing = false

    init(deps: Dependencies) {
        self.deps = deps
    }

    /// Adds every link found in `text` (one or more, separated by spaces or new lines).
    @discardableResult
    func add(_ text: String) -> Int {
        let links = text
            .components(separatedBy: .whitespacesAndNewlines)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "<>\"'")) }
            .filter { !$0.isEmpty }
            .map { $0.contains("://") ? $0 : "https://" + $0 }
            .filter { URL(string: $0)?.host != nil }
        for link in links {
            jobs.append(DownloadJob(url: link))
        }
        if !links.isEmpty {
            Task { await processQueue() }
        }
        return links.count
    }

    func cancel(_ job: DownloadJob) {
        defer { objectWillChange.send() }
        job.cancelRequested = true
        if job.status == .queued {
            job.status = .cancelled
            job.detail = "Cancelled"
        } else {
            job.handle?.cancel()
        }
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

    private func run(_ job: DownloadJob) async {
        guard let ytdlp = deps.paths[.ytdlp], let ffmpeg = deps.paths[.ffmpeg] else {
            job.status = .failed("yt-dlp or ffmpeg is missing. Open Settings → Dependencies to install it.")
            job.detail = ""
            return
        }
        let folder = UserDefaults.standard.string(forKey: Keys.saveFolder) ?? AppDefaults.defaultFolder
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)

        job.status = .running
        job.detail = "Starting…"
        let tempFolder = AppDefaults.supportFolder.appendingPathComponent("tmp/\(job.id.uuidString)").path
        try? FileManager.default.createDirectory(atPath: tempFolder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(atPath: tempFolder)
            objectWillChange.send()
        }
        let args = DownloadArguments.build(url: job.url, ffmpegPath: ffmpeg, tempFolder: tempFolder)
        job.appendLog("$ yt-dlp " + args.map { $0.contains(" ") ? "'\($0)'" : $0 }.joined(separator: " "))

        let status = await ProcessRunner.run(ytdlp, args, onStart: { job.handle = $0 }) { line in
            Self.handle(line, for: job)
        }
        job.handle = nil

        if job.cancelRequested {
            job.status = .cancelled
            job.detail = "Cancelled"
        } else if status == 0 {
            job.progress = 1
            if job.files.isEmpty && job.skippedCount > 0 {
                job.status = .skipped
                job.detail = "Already downloaded. Skipped."
            } else {
                job.status = .finished
                job.detail = job.files.count > 1 ? "Saved \(job.files.count) files" : "Saved"
            }
        } else {
            let message = job.lastError ?? "yt-dlp stopped with code \(status). Open the log for details."
            job.status = .failed(message)
            job.detail = ""
        }
    }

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
}
