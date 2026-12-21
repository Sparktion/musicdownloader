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
    }
}

enum ProcessRunner {
    /// GUI apps don't inherit the shell's PATH, so add the usual Homebrew locations.
    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        let extra = ["/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin"]
        let current = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = (extra + [current]).joined(separator: ":")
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
        onStart: (@MainActor (RunningProcess) -> Void)? = nil,
        onLine: @escaping @MainActor (String) -> Void
    ) async -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = environment
        process.standardInput = FileHandle.nullDevice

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
                    if let line = String(data: lineData, encoding: .utf8), !line.isEmpty {
                        await onLine(line)
                    }
                }
            }
            if !buffer.isEmpty, let line = String(data: buffer, encoding: .utf8) {
                await onLine(line)
            }
            process.waitUntilExit()
            return process.terminationStatus
        }.value
    }

    /// Runs a program and returns its exit status and full output.
    static func output(_ executable: String, _ arguments: [String], includeStderr: Bool = true) async -> (Int32, String) {
        var lines: [String] = []
        let status = await run(executable, arguments, includeStderr: includeStderr) { lines.append($0) }
        return (status, lines.joined(separator: "\n"))
    }
}
