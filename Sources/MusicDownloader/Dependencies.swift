import AppKit
import Foundation

enum Tool: String, CaseIterable, Identifiable {
    case ytdlp = "yt-dlp"
    case ffmpeg
    case deno
    case spotdl

    var id: String { rawValue }
    /// Executable name.
    var command: String { rawValue }
    var name: String { self == .spotdl ? "spotDL" : rawValue }
    var isRequired: Bool { self == .ytdlp || self == .ffmpeg }
    /// spotDL isn't in Homebrew; it's a Python app installed with pipx.
    var usesPipx: Bool { self == .spotdl }
    /// Homebrew formula or pipx package.
    var package: String { rawValue }

    var badge: String? {
        switch self {
        case .deno: "Recommended"
        case .spotdl: "For Spotify"
        default: nil
        }
    }

    var summary: String {
        switch self {
        case .ytdlp: "Downloads audio from YouTube, SoundCloud, Bandcamp and 1,000+ other sites."
        case .ffmpeg: "Converts audio and embeds tags and cover art."
        case .deno: "JavaScript runtime yt-dlp needs for YouTube. Recommended."
        case .spotdl: "Downloads Spotify tracks, albums and playlists: reads the track list and tags from Spotify, then fetches the audio from YouTube Music."
        }
    }

    var versionArguments: [String] { self == .ffmpeg ? ["-version"] : ["--version"] }

    func parseVersion(_ output: String) -> String {
        let first = output.split(separator: "\n").first.map(String.init) ?? ""
        let words = first.split(separator: " ").map(String.init)
        switch self {
        case .ytdlp, .spotdl: return first.trimmingCharacters(in: .whitespaces)
        case .ffmpeg: return words.count > 2 ? words[2] : first
        case .deno: return words.count > 1 ? words[1] : first
        }
    }
}

/// Finds, installs and updates the tools: yt-dlp, ffmpeg and deno through Homebrew,
/// spotDL through pipx (which itself comes from Homebrew).
@MainActor
final class Dependencies: ObservableObject {
    static let homebrewInstallCommand = "/bin/bash -c \"$(curl -fsSL \(homebrewInstallURL))\""

    @Published private(set) var brewPath: String?
    @Published private(set) var paths: [Tool: String] = [:]
    @Published private(set) var versions: [Tool: String] = [:]
    /// Newer version available, by tool.
    @Published private(set) var updates: [Tool: String] = [:]
    @Published private(set) var lastChecked: Date?
    /// Description of the install/update task that is running, if any.
    @Published private(set) var activity: String?
    @Published private(set) var hasRefreshed = false
    @Published var log: [String] = []
    /// True while Homebrew's installer runs in Terminal and the app waits for it.
    @Published private(set) var waitingForHomebrew = false

    private var refreshTask: Task<Void, Never>?
    /// Developer aid for checking the UI: MUSICDOWNLOADER_SIMULATE=fresh-mac pretends nothing is
    /// installed (as on a new Mac); =updates pretends every tool has an update. Nothing is changed.
    private static let simulate = ProcessInfo.processInfo.environment["MUSICDOWNLOADER_SIMULATE"] ?? ""
    private var backgroundCheck: Task<Void, Never>?
    private var didBackgroundCheck = false
    private var homebrewWatcher: Task<Void, Never>?

    var isBusy: Bool { activity != nil }
    var requiredReady: Bool { Tool.allCases.filter(\.isRequired).allSatisfy { paths[$0] != nil } }
    var missing: [Tool] { Tool.allCases.filter { paths[$0] == nil } }

    static var searchDirectories: [String] {
        let fromEnv = (ProcessInfo.processInfo.environment["PATH"] ?? "")
            .split(separator: ":").map(String.init)
        var seen = Set<String>()
        return (ProcessRunner.toolDirectories + fromEnv + ["/usr/bin", "/bin"]).filter { seen.insert($0).inserted }
    }

    static func locate(_ name: String) -> String? {
        for dir in searchDirectories {
            let path = (dir as NSString).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return nil
    }

    /// Where a tool is, including inside pipx's own folders (in case its ~/.local/bin link is missing
    /// or pipx was set up to link somewhere the app can't see).
    static func locate(_ tool: Tool) -> String? {
        if let path = locate(tool.command) { return path }
        guard tool.usesPipx else { return nil }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let homes = ["\(home)/Library/Application Support/pipx", "\(home)/.local/pipx", "\(home)/.local/share/pipx"]
        return homes
            .map { "\($0)/venvs/\(tool.package)/bin/\(tool.command)" }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private func resolvedPath(_ tool: Tool) -> String? {
        paths[tool].map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }
    }

    func isBrewManaged(_ tool: Tool) -> Bool {
        resolvedPath(tool)?.contains("/Cellar/") ?? false
    }

    func isPipxManaged(_ tool: Tool) -> Bool {
        resolvedPath(tool)?.contains("/pipx/venvs/") ?? false
    }

    func refresh() async {
        // Several views ask for a refresh when they appear. Run one at a time, and let a
        // second caller wait for the running one so it never sees a half-filled list.
        if let running = refreshTask { return await running.value }
        let task = Task { await performRefresh() }
        refreshTask = task
        await task.value
        refreshTask = nil
    }

    private func performRefresh() async {
        brewPath = Self.locate("brew")
        if Self.simulate.contains("fresh-mac") {
            brewPath = nil
            paths = [:]
            versions = [:]
            hasRefreshed = true
            return
        }
        for tool in Tool.allCases {
            if let path = Self.locate(tool) {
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
        await backgroundCheck?.value
        guard !tools.isEmpty, !isBusy else { return }
        // Everything installs through Homebrew, so get Homebrew first; installing carries on after.
        guard brewPath != nil else { return installHomebrew() }
        activity = "Installing \(tools.map(\.name).joined(separator: ", "))…"
        let brewTools = tools.filter { !$0.usesPipx }
        if !brewTools.isEmpty {
            await brew(["install"] + brewTools.map(\.package))
        }
        for tool in tools where tool.usesPipx {
            await pipxInstall(tool)
        }
        activity = nil
        await refresh()
    }

    /// Updates the given tools. Homebrew tools get `brew upgrade`, spotDL gets `pipx upgrade`
    /// plus a fresh copy of its own yt-dlp, missing tools get installed, and a yt-dlp installed
    /// some other way uses its own `-U` updater.
    func update(_ tools: [Tool]) async {
        await backgroundCheck?.value
        guard !tools.isEmpty, !isBusy else { return }
        activity = "Updating…"
        let missingTools = tools.filter { paths[$0] == nil }
        let brewTools = tools.filter { paths[$0] != nil && isBrewManaged($0) }
        let pipxTools = tools.filter { paths[$0] != nil && isPipxManaged($0) }
        let otherTools = tools.filter { paths[$0] != nil && !isBrewManaged($0) && !isPipxManaged($0) }

        if !brewTools.isEmpty {
            // `brew update` also updates Homebrew itself.
            await brew(["update"])
            var formulae = brewTools.map(\.package)
            // pipx (which installs spotDL) comes from Homebrew too; keep it current alongside spotDL.
            if tools.contains(.spotdl), Self.locate("pipx") != nil { formulae.append("pipx") }
            await brew(["upgrade"] + formulae)
        }
        let missingBrew = missingTools.filter { !$0.usesPipx }
        if !missingBrew.isEmpty {
            await brew(["install"] + missingBrew.map(\.package))
        }
        for tool in missingTools where tool.usesPipx {
            await pipxInstall(tool)
        }
        for tool in pipxTools {
            await pipxUpgrade(tool)
        }
        for tool in otherTools {
            if tool == .ytdlp, let path = paths[tool] {
                append("$ yt-dlp -U")
                await ProcessRunner.run(path, ["-U"]) { [weak self] in self?.append($0) }
            } else {
                append("\(tool.name) at \(paths[tool] ?? "") wasn't installed with Homebrew or pipx. Update it the way you installed it.")
            }
        }
        activity = nil
        await refresh()
        await checkForUpdates(fetch: false)
    }

    func updateAll() async {
        await update(Tool.allCases)
    }

    /// Checks every tool for updates without blocking anything: runs once per launch.
    /// Install and Update wait for it, since Homebrew allows one command at a time.
    func checkForUpdatesInBackground() {
        guard !didBackgroundCheck, !isBusy else { return }
        didBackgroundCheck = true
        backgroundCheck = Task {
            await performUpdateCheck(fetch: true, quiet: true)
            backgroundCheck = nil
        }
    }

    /// Asks Homebrew (and PyPI, for spotDL) which tools have newer versions.
    func checkForUpdates(fetch: Bool = true) async {
        await backgroundCheck?.value
        guard !isBusy else { return }
        activity = "Checking for updates…"
        await performUpdateCheck(fetch: fetch, quiet: false)
        activity = nil
    }

    private func performUpdateCheck(fetch: Bool, quiet: Bool) async {
        var found: [Tool: String] = [:]
        var json = ""
        if let brewPath {
            // `brew update` refreshes the list of versions and updates Homebrew itself.
            if fetch { await brew(["update"], quiet: quiet) }
            json = await ProcessRunner.output(brewPath, ["outdated", "--formula", "--json=v2"], includeStderr: false).1
        }
        if let data = json.data(using: .utf8),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let formulae = root["formulae"] as? [[String: Any]] {
            for entry in formulae {
                guard let name = entry["name"] as? String, let tool = Tool(rawValue: name), !tool.usesPipx else { continue }
                found[tool] = entry["current_version"] as? String ?? "newer"
            }
        }
        for tool in Tool.allCases where tool.usesPipx {
            if let installed = versions[tool], let latest = await Self.latestPyPIVersion(tool.package),
               Self.isNewer(latest, than: installed) {
                found[tool] = latest
            }
        }
        if Self.simulate.contains("updates") {
            for tool in Tool.allCases where paths[tool] != nil { found[tool] = "(simulated)" }
        }
        updates = found
        lastChecked = Date()
        if !quiet || !found.isEmpty {
            append(found.isEmpty
                   ? "Everything is up to date."
                   : "Updates available: " + found.map { "\($0.key.name) \($0.value)" }.sorted().joined(separator: ", "))
        }
    }

    // MARK: - Homebrew

    static let homebrewInstallURL = "https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh"

    /// Opens Terminal and runs Homebrew's official installer there: it asks for the Mac's
    /// password, which only the user can type. It also installs Apple's Command Line Tools,
    /// which a new Mac doesn't have. The app notices when Homebrew appears and carries on
    /// installing the missing tools.
    func installHomebrew() {
        guard brewPath == nil, !Self.simulate.contains("fresh-mac") else { return }
        let script = AppDefaults.supportFolder.appendingPathComponent("Install Homebrew.command")
        let contents = """
        #!/bin/bash
        clear
        echo "Music Downloader: installing Homebrew with its official installer."
        echo "When asked, type your Mac password (nothing shows while you type) and press Return."
        echo "When it says \"Press RETURN\", press Return to continue."
        echo
        /bin/bash -c "$(curl -fsSL \(Self.homebrewInstallURL))"
        echo
        echo "Finished. You can close this window and go back to Music Downloader."

        """
        do {
            try contents.write(to: script, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        } catch {
            append("Couldn't prepare the Homebrew installer: \(error.localizedDescription)")
            return
        }
        let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        NSWorkspace.shared.open([script], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
        append("Opened Terminal to install Homebrew. Waiting for it to finish…")
        watchForHomebrew()
    }

    /// Checks every few seconds (for up to an hour) until Homebrew is installed,
    /// then installs whatever tools are missing.
    private func watchForHomebrew() {
        homebrewWatcher?.cancel()
        waitingForHomebrew = true
        homebrewWatcher = Task {
            defer { waitingForHomebrew = false }
            for _ in 0..<1200 {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if Task.isCancelled { return }
                if Self.locate("brew") != nil {
                    append("Homebrew is installed.")
                    await refresh()
                    waitingForHomebrew = false
                    await install(missing)
                    return
                }
            }
        }
    }

    func stopWaitingForHomebrew() {
        homebrewWatcher?.cancel()
        waitingForHomebrew = false
    }

    // MARK: - pipx (spotDL)

    /// pipx, installing it with Homebrew first if needed.
    private func pipxPath() async -> String? {
        if let path = Self.locate("pipx") { return path }
        await brew(["install", "pipx"])
        return Self.locate("pipx")
    }

    private func pipxInstall(_ tool: Tool) async {
        guard let pipx = await pipxPath() else {
            append("pipx isn't available, so \(tool.name) can't be installed. Install Homebrew first.")
            return
        }
        await run(pipx, ["install", tool.package])
    }

    private func pipxUpgrade(_ tool: Tool) async {
        guard let pipx = await pipxPath() else {
            append("pipx isn't available, so \(tool.name) can't be updated.")
            return
        }
        await run(pipx, ["upgrade", tool.package])
        if tool == .spotdl {
            // spotDL downloads through its own copy of yt-dlp. YouTube changes often,
            // so keep that copy current too (yt-dlp[default] includes its YouTube helper).
            await run(pipx, ["runpip", tool.package, "install", "--upgrade", "yt-dlp[default]"])
        }
    }

    nonisolated static func latestPyPIVersion(_ package: String) async -> String? {
        guard let url = URL(string: "https://pypi.org/pypi/\(package)/json"),
              let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 15)),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let info = root["info"] as? [String: Any] else { return nil }
        return info["version"] as? String
    }

    /// Compares dotted version numbers ("4.10.0" > "4.6.0").
    nonisolated static func isNewer(_ candidate: String, than installed: String) -> Bool {
        func parts(_ v: String) -> [Int] { v.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 } }
        let a = parts(candidate), b = parts(installed)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    // MARK: - Running commands

    private func brew(_ arguments: [String], quiet: Bool = false) async {
        guard let brewPath else {
            append("Homebrew isn't installed.")
            return
        }
        if quiet {
            _ = await ProcessRunner.output(brewPath, arguments)
        } else {
            await run(brewPath, arguments)
        }
    }

    private func run(_ executable: String, _ arguments: [String]) async {
        let name = (executable as NSString).lastPathComponent
        append("$ \(name) " + arguments.joined(separator: " "))
        let status = await ProcessRunner.run(executable, arguments) { [weak self] in self?.append($0) }
        if status != 0 { append("\(name) exited with code \(status)") }
    }

    func append(_ line: String) {
        log.append(line)
        if log.count > 600 { log.removeFirst(log.count - 600) }
    }
}
