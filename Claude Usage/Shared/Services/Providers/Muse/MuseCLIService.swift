import Foundation

/// Invokes the local `muse` CLI (`muse usage --json`) to read Muse Code
/// subscription allowance without consuming tokens or starting a model turn.
final class MuseCLIService {
    static let shared = MuseCLIService()

    private static let helpTimeoutSeconds: TimeInterval = 5
    private static let usageTimeoutSeconds: TimeInterval = 15
    private static let maxOutputBytes = 64 * 1024
    private static let versionFilePattern = #"^\d+\.\d+\.\d+-R\d+(?:\.\d+)?$"#

    enum InstallLayout: Equatable {
        case versioned(program: String, versionString: String, versionFile: String, version: MuseCLIVersion)
        case unversioned(program: String, launcherPath: String)

        var program: String {
            switch self {
            case .versioned(let program, _, _, _), .unversioned(let program, _):
                return program
            }
        }
    }

    private struct CachedHelp {
        let key: String
        let listsUsage: Bool
    }

    private let cacheLock = NSLock()
    private var cachedHelp: CachedHelp?

    private init() {}

    // MARK: - Executable Discovery

    /// Resolves the `muse` binary path, checking common macOS install locations
    /// first because Finder-launched GUI apps do not inherit shell PATH.
    func resolveExecutablePath(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var candidates: [String] = [
            "\(home)/.local/bin/muse",
            "/opt/homebrew/bin/muse",
            "/usr/local/bin/muse",
            "\(home)/bin/muse"
        ]

        if let pathEnv = environment["PATH"] {
            for dir in pathEnv.split(separator: ":") where !dir.isEmpty {
                let candidate = URL(fileURLWithPath: String(dir)).appendingPathComponent("muse").path
                if !candidates.contains(candidate) {
                    candidates.append(candidate)
                }
            }
        }

        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func isInstalled() -> Bool {
        resolveExecutablePath() != nil
    }

    func resolveInstall(command: String) -> InstallLayout {
        let resolvedURL = URL(fileURLWithPath: command).resolvingSymlinksInPath()
        let launcherPath = resolvedURL.path
        let dirURL = resolvedURL.deletingLastPathComponent()
        let versionFileURL = dirURL.appendingPathComponent(".muse-version")

        if let versionString = readVersionFile(at: versionFileURL.path),
           let parsedVersion = MuseCLIVersion.parse(versionString) {
            let directBinary = dirURL.appendingPathComponent("muse-bin-\(versionString)").path
            let program = FileManager.default.isExecutableFile(atPath: directBinary) ? directBinary : command
            return .versioned(
                program: program,
                versionString: versionString,
                versionFile: versionFileURL.path,
                version: parsedVersion
            )
        }

        return .unversioned(program: command, launcherPath: launcherPath)
    }

    func detectCLI() async -> (path: String, version: MuseCLIVersion?)? {
        guard let path = resolveExecutablePath() else { return nil }
        let install = resolveInstall(command: path)
        switch install {
        case .versioned(_, _, _, let version):
            return (path, version)
        case .unversioned(let program, _):
            let result = try? await runProcess(
                executable: program,
                arguments: ["--version"],
                timeoutSeconds: Self.helpTimeoutSeconds
            )
            let combined = (result?.stdout ?? "") + "\n" + (result?.stderr ?? "")
            return (path, MuseCLIVersion.parse(combined))
        }
    }

    // MARK: - Usage Fetch

    func fetchUsage() async throws -> ClaudeUsage {
        guard let executablePath = resolveExecutablePath() else {
            throw AppError(
                code: .providerCredentialsNotFound,
                message: "error.muse_cli_not_found".localized,
                technicalDetails: "Could not locate executable 'muse' in standard paths or PATH",
                isRecoverable: true,
                recoverySuggestion: "error.muse_cli_not_found.suggestion".localized
            )
        }

        let install = resolveInstall(command: executablePath)

        switch install {
        case .versioned(_, _, _, let version):
            if !version.supportsUsageCommand {
                throw AppError(
                    code: .providerCredentialsNotFound,
                    message: "error.muse_cli_outdated".localized,
                    technicalDetails: "Muse version \(version.formatted) is older than 1.4.13",
                    isRecoverable: true,
                    recoverySuggestion: "error.muse_cli_outdated.suggestion".localized
                )
            }
        case .unversioned(let program, let launcherPath):
            let listsUsage = try await checkUnversionedHelpListsUsage(program: program, launcherPath: launcherPath)
            if !listsUsage {
                throw AppError(
                    code: .providerCredentialsNotFound,
                    message: "error.muse_cli_outdated".localized,
                    technicalDetails: "muse --help does not list the usage subcommand",
                    isRecoverable: true,
                    recoverySuggestion: "error.muse_cli_outdated.suggestion".localized
                )
            }
        }

        let result = try await runProcess(
            executable: install.program,
            arguments: ["usage", "--json"],
            timeoutSeconds: Self.usageTimeoutSeconds
        )

        // Guard against an update swapping `.muse-version` mid-call.
        if case .versioned(_, let expectedVersion, let versionFile, _) = install,
           readVersionFile(at: versionFile) != expectedVersion {
            throw AppError(
                code: .apiInvalidResponse,
                message: "error.muse_invalid_response".localized,
                technicalDetails: "Muse updated during usage refresh",
                isRecoverable: true
            )
        }

        if result.timedOut {
            throw AppError.networkTimeout()
        }

        if result.exitCode != 0 {
            let combined = result.stdout + "\n" + result.stderr
            if Self.outputIndicatesSignInRequired(combined) {
                throw AppError(
                    code: .providerAuthExpired,
                    message: "error.muse_auth_required".localized,
                    technicalDetails: combined.trimmingCharacters(in: .whitespacesAndNewlines),
                    isRecoverable: true,
                    recoverySuggestion: "error.muse_auth_required.suggestion".localized
                )
            }

            if let reading = try? MuseUsageParser.parseStdout(result.stdout) {
                return reading.toClaudeUsage()
            }

            throw AppError(
                code: .apiServerError,
                message: "error.muse_invalid_response".localized,
                technicalDetails: "muse usage exited with status \(result.exitCode): \(result.stderr.prefix(200))",
                isRecoverable: true
            )
        }

        let reading = try MuseUsageParser.parseStdout(result.stdout)
        return reading.toClaudeUsage()
    }

    // MARK: - Helpers

    private func readVersionFile(at path: String) -> String? {
        guard let content = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.range(of: Self.versionFilePattern, options: .regularExpression) != nil else {
            return nil
        }
        return trimmed
    }

    private func checkUnversionedHelpListsUsage(program: String, launcherPath: String) async throws -> Bool {
        let key = launcherIdentityKey(launcherPath)

        if let key {
            cacheLock.lock()
            let cached = cachedHelp
            cacheLock.unlock()
            if let cached, cached.key == key {
                return cached.listsUsage
            }
        }

        let help = try await runProcess(
            executable: program,
            arguments: ["--help"],
            timeoutSeconds: Self.helpTimeoutSeconds
        )

        guard !help.timedOut, help.exitCode == 0 else {
            throw AppError(
                code: .apiInvalidResponse,
                message: "error.muse_invalid_response".localized,
                technicalDetails: "muse --help failed with status \(help.exitCode)",
                isRecoverable: true
            )
        }

        let listsUsage = MuseUsageParser.helpListsUsageCommand(help.stdout)
        if let key {
            cacheLock.lock()
            cachedHelp = CachedHelp(key: key, listsUsage: listsUsage)
            cacheLock.unlock()
        }
        return listsUsage
    }

    private func launcherIdentityKey(_ path: String) -> String? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let mtime = attrs[.modificationDate] as? Date,
              let size = attrs[.size] as? NSNumber else {
            return nil
        }
        return "\(path)|\(mtime.timeIntervalSince1970)|\(size.intValue)"
    }

    private static func outputIndicatesSignInRequired(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("not logged in")
            || lower.contains("not signed in")
            || lower.contains("muse login")
    }

    // MARK: - Process Runner

    struct ProcessResult {
        let exitCode: Int32
        let stdout: String
        let stderr: String
        let timedOut: Bool
    }

    func runProcess(
        executable: String,
        arguments: [String],
        timeoutSeconds: TimeInterval
    ) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments

                let home = FileManager.default.homeDirectoryForCurrentUser.path
                var env = ProcessInfo.processInfo.environment
                env["MUSE_NO_AUTO_UPDATE"] = "1"
                env["MUSE_LOGIN"] = "0"
                env["MUSE_LAUNCHER_INSTALL"] = "0"
                let existingPath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
                env["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:\(existingPath)"
                process.environment = env

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe
                process.standardInput = FileHandle.nullDevice

                let dataLock = NSLock()
                var stdoutData = Data()
                var stderrData = Data()
                var didResume = false
                var didTimeOut = false
                var timeoutWorkItem: DispatchWorkItem?

                func append(_ chunk: Data, to buffer: inout Data) {
                    dataLock.lock()
                    defer { dataLock.unlock() }
                    if buffer.count < Self.maxOutputBytes {
                        let remaining = Self.maxOutputBytes - buffer.count
                        buffer.append(chunk.prefix(remaining))
                    }
                }

                // Reads and the final close are serialized: a readability handler
                // already in flight must not read a descriptor finish() has closed.
                let ioLock = NSLock()
                var pipesClosed = false
                func readChunk(_ handle: FileHandle) -> Data? {
                    ioLock.lock()
                    defer { ioLock.unlock() }
                    return pipesClosed ? nil : handle.availableData
                }

                stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
                    guard let chunk = readChunk(handle) else { return }
                    if chunk.isEmpty {
                        handle.readabilityHandler = nil
                    } else {
                        append(chunk, to: &stdoutData)
                    }
                }

                stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                    guard let chunk = readChunk(handle) else { return }
                    if chunk.isEmpty {
                        handle.readabilityHandler = nil
                    } else {
                        append(chunk, to: &stderrData)
                    }
                }

                func finish(result: Result<ProcessResult, Error>) {
                    dataLock.lock()
                    guard !didResume else {
                        dataLock.unlock()
                        return
                    }
                    didResume = true
                    timeoutWorkItem?.cancel()
                    stdoutPipe.fileHandleForReading.readabilityHandler = nil
                    stderrPipe.fileHandleForReading.readabilityHandler = nil
                    dataLock.unlock()

                    // Releasing a Pipe does not close its descriptors (#393); finish runs
                    // once on every path, after the last read, so close them all here.
                    ioLock.lock()
                    pipesClosed = true
                    for pipe in [stdoutPipe, stderrPipe] {
                        try? pipe.fileHandleForReading.close()
                        try? pipe.fileHandleForWriting.close()
                    }
                    ioLock.unlock()

                    continuation.resume(with: result)
                }

                process.terminationHandler = { proc in
                    let trailingOut = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                    let trailingErr = stderrPipe.fileHandleForReading.readDataToEndOfFile()

                    dataLock.lock()
                    if !trailingOut.isEmpty && stdoutData.count < Self.maxOutputBytes {
                        stdoutData.append(trailingOut.prefix(Self.maxOutputBytes - stdoutData.count))
                    }
                    if !trailingErr.isEmpty && stderrData.count < Self.maxOutputBytes {
                        stderrData.append(trailingErr.prefix(Self.maxOutputBytes - stderrData.count))
                    }
                    let outText = String(data: stdoutData, encoding: .utf8) ?? ""
                    let errText = String(data: stderrData, encoding: .utf8) ?? ""
                    let timedOut = didTimeOut
                    dataLock.unlock()

                    finish(result: .success(ProcessResult(
                        exitCode: proc.terminationStatus,
                        stdout: outText,
                        stderr: errText,
                        timedOut: timedOut
                    )))
                }

                let workItem = DispatchWorkItem {
                    dataLock.lock()
                    didTimeOut = true
                    dataLock.unlock()
                    if process.isRunning {
                        process.terminate()
                    }
                }
                timeoutWorkItem = workItem
                DispatchQueue.global(qos: .utility).asyncAfter(
                    deadline: .now() + timeoutSeconds,
                    execute: workItem
                )

                do {
                    try process.run()
                } catch {
                    finish(result: .failure(AppError(
                        code: .providerCredentialsNotFound,
                        message: "error.muse_cli_not_found".localized,
                        technicalDetails: error.localizedDescription,
                        underlyingError: error,
                        isRecoverable: true,
                        recoverySuggestion: "error.muse_cli_not_found.suggestion".localized
                    )))
                }
            }
        }
    }
}
