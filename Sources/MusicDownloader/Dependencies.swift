import Foundation

enum Tool: String, CaseIterable, Identifiable {
    case ytdlp = "yt-dlp"
    case ffmpeg
    case deno

    var id: String { rawValue }
    var name: String { rawValue }
    var formula: String { rawValue }
    var isRequired: Bool { self != .deno }

    var summary: String {
        switch self {
        case .ytdlp: "Downloads audio from YouTube, SoundCloud, Bandcamp and 1,000+ other sites."
        case .ffmpeg: "Converts audio and embeds tags and cover art."
        case .deno: "JavaScript runtime yt-dlp needs for YouTube. Recommended."
        }
    }

    var versionArguments: [String] { self == .ffmpeg ? ["-version"] : ["--version"] }

    func parseVersion(_ output: String) -> String {
        let first = output.split(separator: "\n").first.map(String.init) ?? ""
        let words = first.split(separator: " ").map(String.init)
        switch self {
        case .ytdlp: return first.trimmingCharacters(in: .whitespaces)
        case .ffmpeg: return words.count > 2 ? words[2] : first
        case .deno: return words.count > 1 ? words[1] : first
        }
    }
}

/// Finds, installs and updates yt-dlp, ffmpeg and deno through Homebrew.
@MainActor
final class Dependencies: ObservableObject {
    static let homebrewInstallCommand =
        "/bin/bash -c \"$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\""

    @Published private(set) var brewPath: String?
    @Published private(set) var paths: [Tool: String] = [:]
    @Published private(set) var versions: [Tool: String] = [:]
    /// Newer version available from Homebrew, by tool.
    @Published private(set) var updates: [Tool: String] = [:]
    @Published private(set) var lastChecked: Date?
    /// Description of the Homebrew task that is running, if any.
    @Published private(set) var activity: String?
    @Published private(set) var hasRefreshed = false
    @Published var log: [String] = []

    var isBusy: Bool { activity != nil }
    var requiredReady: Bool { Tool.allCases.filter(\.isRequired).allSatisfy { paths[$0] != nil } }
    var missing: [Tool] { Tool.allCases.filter { paths[$0] == nil } }

    static var searchDirectories: [String] {
        let preferred = ["/opt/homebrew/bin", "/usr/local/bin"]
        let fromEnv = (ProcessInfo.processInfo.environment["PATH"] ?? "")
            .split(separator: ":").map(String.init)
        var seen = Set<String>()
        return (preferred + fromEnv + ["/usr/bin", "/bin"]).filter { seen.insert($0).inserted }
    }

    static func locate(_ name: String) -> String? {
        for dir in searchDirectories {
            let path = (dir as NSString).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return nil
    }

    func isBrewManaged(_ tool: Tool) -> Bool {
        guard let path = paths[tool] else { return false }
        return URL(fileURLWithPath: path).resolvingSymlinksInPath().path.contains("/Cellar/")
    }

    func refresh() async {
        brewPath = Self.locate("brew")
        for tool in Tool.allCases {
            if let path = Self.locate(tool.rawValue) {
                paths[tool] = path
                let (_, output) = await ProcessRunner.output(path, tool.versionArguments)
                versions[tool] = tool.parseVersion(output)
            } else {
                paths[tool] = nil
                versions[tool] = nil
            }
        }
        updates = updates.filter { paths[$0.key] != nil }
        hasRefreshed = true
    }

    func install(_ tools: [Tool]) async {
        guard !tools.isEmpty, !isBusy else { return }
        let names = tools.map(\.formula)
        activity = "Installing \(names.joined(separator: ", "))…"
        await brew(["install"] + names)
        activity = nil
        await refresh()
    }

    /// Updates the given tools: Homebrew ones with `brew upgrade`, missing ones get installed,
    /// and a yt-dlp installed some other way uses its own `-U` updater.
    func update(_ tools: [Tool]) async {
        guard !tools.isEmpty, !isBusy else { return }
        activity = "Updating…"
        let missingTools = tools.filter { paths[$0] == nil }
        let brewTools = tools.filter { paths[$0] != nil && isBrewManaged($0) }
        let otherTools = tools.filter { paths[$0] != nil && !isBrewManaged($0) }

        if !brewTools.isEmpty {
            await brew(["update"])
            await brew(["upgrade"] + brewTools.map(\.formula))
        }
        if !missingTools.isEmpty {
            await brew(["install"] + missingTools.map(\.formula))
        }
        for tool in otherTools {
            if tool == .ytdlp, let path = paths[tool] {
                append("$ yt-dlp -U")
                await ProcessRunner.run(path, ["-U"]) { [weak self] in self?.append($0) }
            } else {
                append("\(tool.name) at \(paths[tool] ?? "") wasn't installed with Homebrew. Update it the way you installed it.")
            }
        }
        activity = nil
        await refresh()
        await checkForUpdates(fetch: false)
    }

    func updateAll() async {
        await update(Tool.allCases)
    }

    /// Asks Homebrew which of our tools have newer versions.
    func checkForUpdates(fetch: Bool = true) async {
        guard let brewPath, !isBusy else { return }
        activity = "Checking for updates…"
        if fetch { await brew(["update"]) }
        let (_, json) = await ProcessRunner.output(brewPath, ["outdated", "--formula", "--json=v2"], includeStderr: false)
        var found: [Tool: String] = [:]
        if let data = json.data(using: .utf8),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let formulae = root["formulae"] as? [[String: Any]] {
            for entry in formulae {
                guard let name = entry["name"] as? String, let tool = Tool(rawValue: name) else { continue }
                found[tool] = entry["current_version"] as? String ?? "newer"
            }
        }
        updates = found
        lastChecked = Date()
        append(found.isEmpty
               ? "Everything is up to date."
               : "Updates available: " + found.map { "\($0.key.name) \($0.value)" }.sorted().joined(separator: ", "))
        activity = nil
    }

    private func brew(_ arguments: [String]) async {
        guard let brewPath else {
            append("Homebrew isn't installed.")
            return
        }
        append("$ brew " + arguments.joined(separator: " "))
        let status = await ProcessRunner.run(brewPath, arguments) { [weak self] in self?.append($0) }
        if status != 0 { append("brew exited with code \(status)") }
    }

    func append(_ line: String) {
        log.append(line)
        if log.count > 600 { log.removeFirst(log.count - 600) }
    }
}
