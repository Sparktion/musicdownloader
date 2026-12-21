import Foundation

/// A handle to a running child process so it can be cancelled.
final class RunningProcess {
    let process: Process

    init(process: Process) {
        self.process = process
    }

    /// Stops the process and any children it started (yt-dlp runs ffmpeg as a child).
    func cancel() {
        guard process.isRunning else { return }
        let pkill = Process()
        pkill.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        pkill.arguments = ["-TERM", "-P", String(process.processIdentifier)]
        try? pkill.run()
        pkill.waitUntilExit()
        process.terminate()
        // Programs may catch the polite stop (spotDL does, to exit cleanly).
        // If one is still running after 10 seconds, force it.
        let pid = process.processIdentifier
        DispatchQueue.global().asyncAfter(deadline: .now() + 10) { [process] in
            guard process.isRunning else { return }
            let force = Process()
            force.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
            force.arguments = ["-KILL", "-P", String(pid)]
            try? force.run()
            force.waitUntilExit()
            kill(pid, SIGKILL)
        }
    }
}

enum ProcessRunner {
    /// Folders searched for tools before the inherited PATH. GUI apps don't get the shell's PATH,
    /// so this adds Homebrew's folders, pipx's ~/.local/bin (spotDL) and MacPorts.
    static let toolDirectories: [String] = [
        "/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin",
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin").path,
        "/opt/local/bin",
    ]

    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        let current = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = (toolDirectories + [current]).joined(separator: ":")
        env["NO_COLOR"] = "1"
        env["PYTHONUNBUFFERED"] = "1"
        env["HOMEBREW_NO_ENV_HINTS"] = "1"
        env["HOMEBREW_NO_COLOR"] = "1"
        return env
    }

    /// Runs a program, calling `onLine` on the main actor for each line of output.
    /// Returns the exit status (or -1 if the program could not be started).
    @discardableResult
    static func run(
        _ executable: String,
        _ arguments: [String],
        includeStderr: Bool = true,
        extraEnvironment: [String: String] = [:],
        currentDirectory: String? = nil,
        onStart: (@MainActor (RunningProcess) -> Void)? = nil,
        onLine: @escaping @MainActor (String) -> Void
    ) async -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = environment.merging(extraEnvironment) { _, new in new }
        if let currentDirectory {
            process.currentDirectoryURL = URL(fileURLWithPath: currentDirectory, isDirectory: true)
        }
        process.standardInput = FileHandle.nullDevice
        // Exit is reported through terminationHandler, not waitUntilExit: called from a Swift
        // concurrency thread, waitUntilExit sometimes never returned for a program that had exited.
        let exit = ExitWaiter()
        process.terminationHandler = { exit.finish($0.terminationStatus) }

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = includeStderr ? pipe : FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            await onLine("Could not start \(executable): \(error.localizedDescription)")
            return -1
        }

        let handle = RunningProcess(process: process)
        if let onStart { await onStart(handle) }

        return await Task.detached {
            let reader = pipe.fileHandleForReading
            var buffer = Data()
            while true {
                let chunk = reader.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let index = buffer.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
                    let lineData = buffer[buffer.startIndex..<index]
                    buffer.removeSubrange(buffer.startIndex...index)
                    // Decoding never fails: a stray invalid byte becomes U+FFFD instead of losing the line.
                    let line = String(decoding: lineData, as: UTF8.self)
                    if !line.isEmpty { await onLine(line) }
                }
            }
            if !buffer.isEmpty {
                await onLine(String(decoding: buffer, as: UTF8.self))
            }
            return await exit.wait()
        }.value
    }

    /// Runs a program and returns its exit status and full output.
    static func output(_ executable: String, _ arguments: [String], includeStderr: Bool = true,
                       extraEnvironment: [String: String] = [:]) async -> (Int32, String) {
        var lines: [String] = []
        let status = await run(executable, arguments, includeStderr: includeStderr,
                               extraEnvironment: extraEnvironment) { lines.append($0) }
        return (status, lines.joined(separator: "\n"))
    }
}

/// Hands a process's exit status to whoever awaits it, whichever of the two happens first.
private final class ExitWaiter: @unchecked Sendable {
    private let lock = NSLock()
    private var status: Int32?
    private var continuation: CheckedContinuation<Int32, Never>?

    func finish(_ value: Int32) {
        lock.lock()
        if let continuation {
            self.continuation = nil
            lock.unlock()
            continuation.resume(returning: value)
        } else {
            status = value
            lock.unlock()
        }
    }

    func wait() async -> Int32 {
        await withCheckedContinuation { continuation in
            lock.lock()
            if let status {
                lock.unlock()
                continuation.resume(returning: status)
            } else {
                self.continuation = continuation
                lock.unlock()
            }
        }
    }
}
