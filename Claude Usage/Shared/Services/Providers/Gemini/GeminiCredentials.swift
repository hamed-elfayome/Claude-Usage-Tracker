//
//  GeminiCredentials.swift
//  Claude Usage
//
//  Reads the Gemini CLI's own Google login (`~/.gemini/oauth_creds.json`).
//  The app never writes that file, never stores its tokens and never logs
//  them: a token refreshed here lives in memory only.
//

import Foundation

nonisolated struct GeminiOAuthCredentials: Equatable {
    let accessToken: String
    let refreshToken: String?
    /// `expiry_date` in the file is milliseconds since 1970.
    let expiryDate: Date?
    /// The signed-in account, from the `id_token` claims when present.
    let email: String?

    /// `GEMINI_CLI_HOME` moves the CLI's `.gemini` directory, as the CLI itself allows.
    static func defaultFileURL(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        let base = environment["GEMINI_CLI_HOME"].flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0, isDirectory: true) : nil }
            ?? FileManager.default.homeDirectoryForCurrentUser
        return base.appendingPathComponent(".gemini/oauth_creds.json")
    }

    static func load(from url: URL = defaultFileURL()) -> GeminiOAuthCredentials? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return parse(data)
    }

    static func fileExists(at url: URL = defaultFileURL()) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    static func parse(_ data: Data) -> GeminiOAuthCredentials? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = object["access_token"] as? String, !access.isEmpty else { return nil }
        let refresh = (object["refresh_token"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let expiry = (object["expiry_date"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
        let email = (object["id_token"] as? String).flatMap(emailFromIDToken)
        return GeminiOAuthCredentials(accessToken: access, refreshToken: refresh, expiryDate: expiry, email: email)
    }

    /// Expired, or within a minute of it.
    func isExpired(now: Date = Date()) -> Bool {
        guard let expiryDate else { return false }
        return expiryDate.timeIntervalSince(now) < 60
    }

    /// The `email` claim of a JWT, without verifying it (display only).
    static func emailFromIDToken(_ token: String) -> String? {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var payload = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while payload.count % 4 != 0 { payload += "=" }
        guard let data = Data(base64Encoded: payload),
              let claims = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return claims["email"] as? String
    }
}

/// The OAuth client the Gemini CLI signs in with. It is public (the CLI
/// publishes it as an installed-app client), but the app does not ship a copy:
/// it reads the values from the gemini-cli installed on this Mac, so a token is
/// only ever refreshed for the client that issued it.
nonisolated struct GeminiOAuthClient: Equatable {
    let clientID: String
    let clientSecret: String

    static let idPattern = #"OAUTH_CLIENT_ID\s*=\s*['"]([0-9]+-[A-Za-z0-9_]+\.apps\.googleusercontent\.com)['"]"#
    static let secretPattern = #"OAUTH_CLIENT_SECRET\s*=\s*['"]([A-Za-z0-9_\-]+)['"]"#

    /// Finds both constants in one JavaScript source.
    static func extract(fromJavaScript source: String) -> GeminiOAuthClient? {
        guard let id = firstCapture(idPattern, in: source),
              let secret = firstCapture(secretPattern, in: source) else { return nil }
        return GeminiOAuthClient(clientID: id, clientSecret: secret)
    }

    private static func firstCapture(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }
}

/// Locates the installed gemini-cli package and reads its OAuth client.
nonisolated enum GeminiCLILocator {
    /// `GEMINI_OAUTH_CLIENT_ID` / `GEMINI_OAUTH_CLIENT_SECRET` override the lookup.
    static func oauthClient(environment: [String: String] = ProcessInfo.processInfo.environment) -> GeminiOAuthClient? {
        // The package is large (a scan reads ~100 MB of JavaScript): reuse a found
        // client, and re-scan for a missing one at most every 10 minutes.
        if let id = environment["GEMINI_OAUTH_CLIENT_ID"], let secret = environment["GEMINI_OAUTH_CLIENT_SECRET"],
           !id.isEmpty, !secret.isEmpty {
            return GeminiOAuthClient(clientID: id, clientSecret: secret)
        }
        if let cached = ClientCache.shared.lookup() { return cached.client }
        let found = scanForClient(environment: environment)
        ClientCache.shared.store(found)
        return found
    }

    private final class ClientCache: @unchecked Sendable {
        static let shared = ClientCache()
        private let lock = NSLock()
        private var entry: (client: GeminiOAuthClient?, at: Date)?

        /// The cached answer, if still fresh (a found client stays valid).
        func lookup() -> (client: GeminiOAuthClient?, Void)? {
            lock.lock(); defer { lock.unlock() }
            guard let entry else { return nil }
            if entry.client != nil || Date().timeIntervalSince(entry.at) < 600 { return (entry.client, ()) }
            return nil
        }

        func store(_ client: GeminiOAuthClient?) {
            lock.lock(); entry = (client, Date()); lock.unlock()
        }
    }

    private static func scanForClient(environment: [String: String]) -> GeminiOAuthClient? {
        if let id = environment["GEMINI_OAUTH_CLIENT_ID"], let secret = environment["GEMINI_OAUTH_CLIENT_SECRET"],
           !id.isEmpty, !secret.isEmpty {
            return GeminiOAuthClient(clientID: id, clientSecret: secret)
        }
        for root in packageRoots(environment: environment) {
            if let client = searchPackage(at: root) { return client }
        }
        return nil
    }

    /// The `gemini` executable, if one is installed in a usual place.
    static func executable(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
        executableCandidates(environment: environment).first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    private static func executableCandidates(environment: [String: String]) -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var dirs = ["/opt/homebrew/bin", "/usr/local/bin", home.appendingPathComponent(".local/bin").path,
                    home.appendingPathComponent(".npm-global/bin").path, home.appendingPathComponent(".volta/bin").path,
                    home.appendingPathComponent(".bun/bin").path]
        if let path = environment["PATH"] { dirs += path.split(separator: ":").map(String.init) }
        var seen = Set<String>()
        return dirs.filter { seen.insert($0).inserted }.map { URL(fileURLWithPath: $0).appendingPathComponent("gemini") }
    }

    /// Package directories to search: the one the `gemini` executable links into,
    /// then the usual global npm and Homebrew locations.
    static func packageRoots(environment: [String: String]) -> [URL] {
        var roots: [URL] = []
        if let exe = executable(environment: environment) {
            var dir = exe.resolvingSymlinksInPath().deletingLastPathComponent()
            for _ in 0..<6 {
                if isGeminiPackage(dir) { roots.append(dir); break }
                let nested = dir.appendingPathComponent("lib/node_modules/@google/gemini-cli")
                if isGeminiPackage(nested) { roots.append(nested); break }
                dir = dir.deletingLastPathComponent()
            }
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let fixed = ["/opt/homebrew/lib/node_modules/@google/gemini-cli",
                     "/usr/local/lib/node_modules/@google/gemini-cli",
                     home.appendingPathComponent(".npm-global/lib/node_modules/@google/gemini-cli").path]
        roots += fixed.map { URL(fileURLWithPath: $0, isDirectory: true) }.filter(isGeminiPackage)
        for cellar in ["/opt/homebrew/Cellar/gemini-cli", "/usr/local/Cellar/gemini-cli"] {
            let versions = (try? FileManager.default.contentsOfDirectory(atPath: cellar)) ?? []
            for version in versions.sorted(by: >) {
                let dir = URL(fileURLWithPath: cellar).appendingPathComponent(version).appendingPathComponent("libexec/lib/node_modules/@google/gemini-cli")
                if isGeminiPackage(dir) { roots.append(dir) }
            }
        }
        var seen = Set<String>()
        return roots.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    private static func isGeminiPackage(_ dir: URL) -> Bool {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("package.json")),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return (object["name"] as? String) == "@google/gemini-cli"
    }

    /// Scans the package's JavaScript (its own and the bundled core package's),
    /// files named like the OAuth module first. Bounded so a huge tree can't stall.
    static func searchPackage(at root: URL) -> GeminiOAuthClient? {
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey], options: [.skipsHiddenFiles]
        ) else { return nil }
        var preferred: [URL] = []
        var others: [URL] = []
        var visited = 0
        for case let url as URL in enumerator {
            visited += 1
            if visited > 20_000 { break }
            // Relative to the package root: the root itself usually sits under a
            // global node_modules, which must not count.
            let path = String(url.path.dropFirst(root.path.count))
            // Only this CLI and its core library, not every dependency.
            if let range = path.range(of: "/node_modules/") {
                let inside = path[range.upperBound...]
                let onTheWay = inside == "@google" || inside.isEmpty
                if !onTheWay && !inside.hasPrefix("@google/gemini-cli") {
                    enumerator.skipDescendants()
                    continue
                }
            }
            guard url.pathExtension == "js" || url.pathExtension == "mjs" || url.pathExtension == "cjs" else { continue }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size > 0, size < 40_000_000 else { continue }
            if url.lastPathComponent.lowercased().contains("oauth") { preferred.append(url) } else { others.append(url) }
        }
        for url in preferred + others {
            guard let text = try? String(contentsOf: url, encoding: .utf8), text.contains("OAUTH_CLIENT_ID") else { continue }
            if let client = GeminiOAuthClient.extract(fromJavaScript: text) { return client }
        }
        return nil
    }
}
