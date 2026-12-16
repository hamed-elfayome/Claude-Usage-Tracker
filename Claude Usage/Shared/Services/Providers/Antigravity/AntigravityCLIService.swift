import Foundation

/// Invokes the local `agy` CLI (`agy usage --output-format json`) to read
/// Antigravity quota without consuming tokens or opening browser windows.
final class AntigravityCLIService {
    static let shared = AntigravityCLIService()

    private static let versionTimeoutSeconds: TimeInterval = 5
    private static let usageTimeoutSeconds: TimeInterval = 30
    private static let maxOutputBytes = 512 * 1024

    private struct CachedVersion {
        let path: String
        let modificationDate: Date?
        let version: AntigravityCLIVersion
    }

    private let cacheLock = NSLock()
    private var cachedVersion: CachedVersion?

    private init() {}

    // MARK: - Executable Discovery

    /// Resolves the `agy` binary path, checking common macOS install locations
    /// first because Finder-launched GUI apps do not inherit Homebrew's PATH.
    func resolveExecutablePath(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var candidates: [String] = [
            "/opt/homebrew/bin/agy",
            "/usr/local/bin/agy",
            "\(home)/.local/bin/agy",
            "\(home)/bin/agy",
            "\(home)/.antigravity/bin/agy",
            "\(home)/.gemini/bin/agy"
        ]

        if let pathEnv = environment["PATH"] {
            for dir in pathEnv.split(separator: ":") where !dir.isEmpty {
                let candidate = URL(fileURLWithPath: String(dir)).appendingPathComponent("agy").path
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

    func detectCLI() async -> (path: String, version: AntigravityCLIVersion?)? {
        guard let path = resolveExecutablePath() else { return nil }
        let version = try? await resolveVersion(executablePath: path)
        return (path, version)
    }

    // MARK: - Usage Fetch

    func fetchUsage(includeThirdParty: Bool = true) async throws -> ClaudeUsage {
        guard let executablePath = resolveExecutablePath() else {
            throw AppError(
                code: .providerCredentialsNotFound,
                message: "error.antigravity_cli_not_found".localized,
                technicalDetails: "Could not locate executable 'agy' in standard paths or PATH",
                isRecoverable: true,
                recoverySuggestion: "error.antigravity_cli_not_found.suggestion".localized
            )
        }

        let version = try await resolveVersion(executablePath: executablePath)
        let args = try AntigravityCLIVersion.argsForVersion(version)

        let result = try await runProcess(
            executable: executablePath,
            arguments: args,
            timeoutSeconds: Self.usageTimeoutSeconds
        )

        // Try parsing stdout even on non-zero exit so structured JSON errors surface cleanly.
        if let reading = try? AntigravityUsageParser.parseStdout(result.stdout) {
            return reading.toClaudeUsage(includeThirdParty: includeThirdParty)
        }

        if result.timedOut {
            throw AppError.networkTimeout()
        }

        if Self.stderrIndicatesSignInRequired(result.stderr) {
            throw AppError(
                code: .providerAuthExpired,
                message: "error.antigravity_auth_required".localized,
                technicalDetails: result.stderr.trimmingCharacters(in: .whitespacesAndNewlines),
                isRecoverable: true,
                recoverySuggestion: "error.antigravity_auth_required.suggestion".localized
            )
        }

        // Re-run parser to throw the most specific error from stdout (e.g. model turn or ERROR envelope).
        let reading = try AntigravityUsageParser.parseStdout(result.stdout)
        return reading.toClaudeUsage(includeThirdParty: includeThirdParty)
    }

    // MARK: - Version Resolution

    private func resolveVersion(executablePath: String) async throws -> AntigravityCLIVersion {
        let mtime = (try? FileManager.default.attributesOfItem(atPath: executablePath)[.modificationDate]) as? Date

        cacheLock.lock()
        if let cached = cachedVersion,
           cached.path == executablePath,
           cached.modificationDate == mtime {
            cacheLock.unlock()
            return cached.version
        }
        cacheLock.unlock()

        let result = try await runProcess(
            executable: executablePath,
            arguments: ["--version"],
            timeoutSeconds: Self.versionTimeoutSeconds
        )

        let combined = result.stdout + "\n" + result.stderr
        guard let parsed = AntigravityCLIVersion.parse(combined) else {
            throw AppError(
                code: .apiInvalidResponse,
                message: "error.antigravity_invalid_response".localized,
                technicalDetails: "Could not parse agy --version output: \(combined.prefix(200))",
                isRecoverable: true
            )
        }

        cacheLock.lock()
        cachedVersion = CachedVersion(path: executablePath, modificationDate: mtime, version: parsed)
        cacheLock.unlock()

        return parsed
    }

    // MARK: - Process Runner

    private struct ProcessResult {
        let exitCode: Int32
        let stdout: String
        let stderr: String
        let timedOut: Bool
    }

    private func runProcess(
        executable: String,
        arguments: [String],
        timeoutSeconds: TimeInterval
    ) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments

                var env = ProcessInfo.processInfo.environment
                env["AGY_CLI_DISABLE_AUTO_UPDATE"] = "true"
                let existingPath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
                env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(existingPath)"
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

                stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
                    let chunk = handle.availableData
                    if chunk.isEmpty {
                        handle.readabilityHandler = nil
                    } else {
                        append(chunk, to: &stdoutData)
                    }
                }

                stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                    let chunk = handle.availableData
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

                    continuation.resume(with: result)
                }

                process.terminationHandler = { proc in
                    // Drain any remaining buffered bytes after EOF.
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
                        message: "error.antigravity_cli_not_found".localized,
                        technicalDetails: error.localizedDescription,
                        underlyingError: error,
                        isRecoverable: true,
                        recoverySuggestion: "error.antigravity_cli_not_found.suggestion".localized
                    )))
                }
            }
        }
    }

    private static func stderrIndicatesSignInRequired(_ stderr: String) -> Bool {
        let lower = stderr.lowercased()
        return lower.contains("sign in")
            || lower.contains("not logged in")
            || lower.contains("login required")
            || lower.contains("oauth")
            || lower.contains("authenticate")
    }
}
