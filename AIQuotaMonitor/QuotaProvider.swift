import Foundation
import SQLite3

enum DetectedModelSource: Sendable, Equatable {
    case active
    case configured
    case simulated
    case unavailable
}

struct DetectedModelInfo: Sendable, Equatable {
    let displayName: String?
    let source: DetectedModelSource

    static let unavailable = DetectedModelInfo(displayName: nil, source: .unavailable)
}

enum ProviderModelDetector {
    /// Detects the active or configured model locally without sending AI prompts or inventing data.
    static func detectModel(for kind: AgentKind) -> DetectedModelInfo {
        switch kind {
        case .claudeCode, .grok:
            return .unavailable
        case .codex:
            return detectCodexModel()
        case .antigravity:
            return detectAntigravityModel()
        }
    }

    // MARK: - Codex Model Detection (Session JSONL / SQLite -> config.toml)

    private static func detectCodexModel() -> DetectedModelInfo {
        let home = NSHomeDirectory()
        let codexDir = "\(home)/.codex"

        // 1. Check most recent active session rollout JSONL (turn_context).
        if let active = readLatestCodexSessionModel(sessionsRoot: "\(codexDir)/sessions") {
            return DetectedModelInfo(
                displayName: formatCodexModel(slug: active.model, effort: active.effort),
                source: .active
            )
        }

        // 2. Check Codex state_5.sqlite latest thread.
        if let dbActive = readLatestCodexSQLiteModel(dbPath: "\(codexDir)/state_5.sqlite") {
            return DetectedModelInfo(
                displayName: formatCodexModel(slug: dbActive.model, effort: dbActive.effort),
                source: .active
            )
        }

        // 3. Fall back to explicitly configured model in ~/.codex/config.toml (distinguished as configured).
        if let configured = readCodexConfiguredModel(configPath: "\(codexDir)/config.toml") {
            return DetectedModelInfo(
                displayName: formatCodexModel(slug: configured.model, effort: configured.effort),
                source: .configured
            )
        }

        return .unavailable
    }

    private static func readLatestCodexSessionModel(sessionsRoot: String) -> (model: String, effort: String?)? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: sessionsRoot) else { return nil }

        var newestFile: (url: URL, mtime: Date)?
        if let enumerator = fm.enumerator(
            at: URL(fileURLWithPath: sessionsRoot),
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) {
            for case let fileURL as URL in enumerator where fileURL.pathExtension == "jsonl" {
                guard let values = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                      values.isRegularFile == true,
                      let mtime = values.contentModificationDate
                else { continue }
                if newestFile == nil || mtime > newestFile!.mtime {
                    newestFile = (fileURL, mtime)
                }
            }
        }

        guard let targetURL = newestFile?.url,
              let content = try? String(contentsOf: targetURL, encoding: .utf8)
        else { return nil }

        // Scan backwards for the most recent turn_context entry.
        let lines = content.split(whereSeparator: \.isNewline)
        for line in lines.reversed() {
            guard line.contains("\"turn_context\""),
                  let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  obj["type"] as? String == "turn_context",
                  let payload = obj["payload"] as? [String: Any],
                  let model = payload["model"] as? String, !model.isEmpty
            else { continue }

            let effort = (payload["effort"] as? String) ?? (payload["reasoning_effort"] as? String)
            return (model, effort)
        }
        return nil
    }

    private static func readLatestCodexSQLiteModel(dbPath: String) -> (model: String, effort: String?)? {
        guard FileManager.default.fileExists(atPath: dbPath) else { return nil }
        var db: OpaquePointer?
        let uri = "file:\(dbPath)?mode=ro"
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else {
            sqlite3_close(db)
            return nil
        }
        defer { sqlite3_close(db) }

        let sql = "SELECT model, reasoning_effort FROM threads WHERE model IS NOT NULL AND model != '' ORDER BY updated_at DESC LIMIT 1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }

        guard sqlite3_step(stmt) == SQLITE_ROW,
              let modelCStr = sqlite3_column_text(stmt, 0)
        else { return nil }

        let model = String(cString: modelCStr)
        let effort: String? = sqlite3_column_text(stmt, 1).map { String(cString: $0) }
        return (model, effort)
    }

    private static func readCodexConfiguredModel(configPath: String) -> (model: String, effort: String?)? {
        guard let text = try? String(contentsOfFile: configPath, encoding: .utf8) else { return nil }
        var model: String?
        var effort: String?

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") { break } // Only top-level config keys
            if line.hasPrefix("#") || line.isEmpty { continue }

            if line.hasPrefix("model ") || line.hasPrefix("model=") {
                model = parseTomlStringValue(line)
            } else if line.hasPrefix("model_reasoning_effort") {
                effort = parseTomlStringValue(line)
            }
        }

        guard let model, !model.isEmpty else { return nil }
        return (model, effort)
    }

    private static func parseTomlStringValue(_ line: String) -> String? {
        guard let eqIndex = line.firstIndex(of: "=") else { return nil }
        var value = line[line.index(after: eqIndex)...].trimmingCharacters(in: .whitespaces)
        if let hashIndex = value.firstIndex(of: "#") {
            value = value[..<hashIndex].trimmingCharacters(in: .whitespaces)
        }
        value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        return value.isEmpty ? nil : value
    }

    // MARK: - Antigravity Model Detection (Active Transcript -> CLI settings.json)

    private static func detectAntigravityModel() -> DetectedModelInfo {
        let home = NSHomeDirectory()
        let brainDirs = [
            "\(home)/.gemini/antigravity/brain",
            "\(home)/.gemini/antigravity-cli/brain",
        ]

        // 1. Check most recently updated Antigravity transcript for actual active model.
        if let activeSlug = readLatestAntigravityTranscriptModel(brainDirs: brainDirs) {
            return DetectedModelInfo(
                displayName: formatAntigravityModel(slug: activeSlug),
                source: .active
            )
        }

        // 2. Fall back to configured model in ~/.gemini/antigravity-cli/settings.json.
        let settingsPath = "\(home)/.gemini/antigravity-cli/settings.json"
        if let data = try? Data(contentsOf: URL(fileURLWithPath: settingsPath)),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let modelSlug = obj["model"] as? String, !modelSlug.isEmpty {
            let effort = obj["effort"] as? String
            return DetectedModelInfo(
                displayName: formatAntigravityModel(slug: modelSlug, explicitEffort: effort),
                source: .configured
            )
        }

        return .unavailable
    }

    private static func readLatestAntigravityTranscriptModel(brainDirs: [String]) -> String? {
        let fm = FileManager.default
        var newestTranscript: (url: URL, mtime: Date)?

        for dir in brainDirs where fm.fileExists(atPath: dir) {
            guard let subdirs = try? fm.contentsOfDirectory(
                at: URL(fileURLWithPath: dir),
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for convDir in subdirs {
                let transcriptURL = convDir
                    .appendingPathComponent(".system_generated")
                    .appendingPathComponent("logs")
                    .appendingPathComponent("transcript.jsonl")
                guard fm.fileExists(atPath: transcriptURL.path),
                      let values = try? transcriptURL.resourceValues(forKeys: [.contentModificationDateKey]),
                      let mtime = values.contentModificationDate
                else { continue }

                if newestTranscript == nil || mtime > newestTranscript!.mtime {
                    newestTranscript = (transcriptURL, mtime)
                }
            }
        }

        guard let targetURL = newestTranscript?.url else { return nil }

        // Read the tail of the JSONL file (up to last 256 KB) to stay fast on long conversations.
        guard let handle = try? FileHandle(forReadingFrom: targetURL) else { return nil }
        defer { try? handle.close() }

        let fileSize = (try? handle.seekToEnd()) ?? 0
        let readSize: UInt64 = min(fileSize, 262_144)
        if fileSize > readSize {
            try? handle.seek(toOffset: fileSize - readSize)
        } else {
            try? handle.seek(toOffset: 0)
        }
        guard let tailData = try? handle.readToEnd(),
              let text = String(data: tailData, encoding: .utf8)
        else { return nil }

        for line in text.split(whereSeparator: \.isNewline).reversed() {
            guard line.contains("\"model\""),
                  let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let model = obj["model"] as? String, !model.isEmpty
            else { continue }
            return model
        }
        return nil
    }

    // MARK: - Human-Readable Model Formatting

    private static func formatEffort(_ effort: String?) -> String? {
        guard let raw = effort?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        switch raw.lowercased() {
        case "low": return "Low"
        case "medium", "med": return "Medium"
        case "high": return "High"
        case "xhigh": return "XHigh"
        case "max": return "Max"
        case "ultra": return "Ultra"
        case "none", "minimal": return nil
        default: return raw.prefix(1).uppercased() + raw.dropFirst().lowercased()
        }
    }

    private static func formatCodexModel(slug: String, effort: String?) -> String {
        let trimmed = slug.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "-").map(String.init)
        var formattedParts: [String] = []
        var i = 0
        while i < parts.count {
            let p = parts[i]
            let lower = p.lowercased()
            if lower == "gpt", i + 1 < parts.count {
                formattedParts.append("GPT-\(parts[i + 1])")
                i += 2
            } else if lower == "oss" {
                formattedParts.append("OSS")
                i += 1
            } else if lower.hasPrefix("o") && lower.dropFirst().allSatisfy({ $0.isNumber }) {
                formattedParts.append(lower)
                i += 1
            } else {
                formattedParts.append(p.prefix(1).uppercased() + p.dropFirst())
                i += 1
            }
        }
        let base = formattedParts.joined(separator: " ")
        if let effortLabel = formatEffort(effort) {
            return "\(base) (\(effortLabel))"
        }
        return base
    }

    private static func formatAntigravityModel(slug: String, explicitEffort: String? = nil) -> String {
        var parts = slug.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "-")
            .map(String.init)

        var effort = explicitEffort
        if effort == nil, let last = parts.last,
           ["low", "medium", "high", "xhigh", "max", "ultra"].contains(last.lowercased()) {
            effort = parts.removeLast()
        }

        // Handle "claude-opus-5-5" / "claude-sonnet-4-6" dotted versions cleanly.
        var rendered: [String] = []
        var i = 0
        while i < parts.count {
            let p = parts[i]
            let lower = p.lowercased()
            if lower == "gpt", i + 1 < parts.count, parts[i + 1].lowercased() == "oss" {
                rendered.append("GPT-OSS")
                i += 2
            } else if lower == "gpt", i + 1 < parts.count {
                rendered.append("GPT-\(parts[i + 1])")
                i += 2
            } else if p.allSatisfy({ $0.isNumber }), i + 1 < parts.count, parts[i + 1].allSatisfy({ $0.isNumber }) {
                rendered.append("\(p).\(parts[i + 1])")
                i += 2
            } else if lower.hasSuffix("b") && lower.dropLast().allSatisfy({ $0.isNumber }) {
                rendered.append(lower.uppercased())
                i += 1
            } else {
                rendered.append(p.prefix(1).uppercased() + p.dropFirst())
                i += 1
            }
        }

        let base = rendered.joined(separator: " ")
        if let effortLabel = formatEffort(effort) {
            return "\(base) (\(effortLabel))"
        }
        return base
    }
}

struct LiveQuotaData: Sendable, Equatable {
    let primaryRemainingPercent: Double   // 5-hour session remaining (0...100)
    let primaryResetsAt: Date?
    let weeklyRemainingPercent: Double?   // Weekly remaining (0...100)
    let weeklyResetsAt: Date?
    let fetchedAt: Date
    var modelLabel: String? = nil
    var detail: String? = nil
}

enum QuotaFetchResult: Sendable {
    case live(LiveQuotaData)
    case unauthenticated(reason: String)
    case error(reason: String)
}

enum ProviderAuthDetector {
    static func isAuthenticated(for kind: AgentKind) -> Bool {
        let fm = FileManager.default
        let home = NSHomeDirectory()

        switch kind {
        case .grok:
            return false
        case .codex:
            let authPaths = [
                "\(home)/.codex/auth.json",
                "\(home)/.config/codex/auth.json",
            ]
            return authPaths.contains { hasNonEmptyFile(atPath: $0, fileManager: fm) }

        case .antigravity:
            let agyPaths = [
                "\(home)/.local/bin/agy",
                "/opt/homebrew/bin/agy",
                "/usr/local/bin/agy",
            ]
            let hasAgyBinary = agyPaths.contains { fm.isExecutableFile(atPath: $0) }
            let statePaths = [
                "\(home)/.gemini/antigravity/installation_id",
                "\(home)/.gemini/antigravity-cli/installation_id",
                "\(home)/.gemini/antigravity-cli/settings.json",
                "\(home)/Library/Application Support/Antigravity",
            ]
            let hasLocalState = statePaths.contains { fm.fileExists(atPath: $0) }
            return hasAgyBinary && hasLocalState

        case .claudeCode:
            let authPaths = [
                "\(home)/.claude/.credentials.json",
                "\(home)/.claude/credentials.json",
                "\(home)/.claude.json",
            ]
            return authPaths.contains { hasNonEmptyFile(atPath: $0, fileManager: fm) }
        }
    }

    static func looksUnauthenticated(diagnostic: String?) -> Bool {
        guard let lower = diagnostic?.lowercased(), !lower.isEmpty else { return false }
        let markers = [
            "not logged in",
            "login required",
            "unauthenticated",
            "unauthorized",
            "401",
            "no credentials",
            "missing credentials",
            "no account",
            "sign in",
            "not signed in",
            "logged out",
            "authentication required",
        ]
        return markers.contains { lower.contains($0) }
    }

    private static func hasNonEmptyFile(atPath path: String, fileManager: FileManager) -> Bool {
        guard fileManager.fileExists(atPath: path),
              let attrs = try? fileManager.attributesOfItem(atPath: path),
              let size = attrs[.size] as? NSNumber
        else { return false }
        return size.intValue > 0
    }
}

enum CodexBarQuotaProvider {
    private static let knownCodexBarPaths: [String] = {
        let home = NSHomeDirectory()
        var paths: [String] = []
        if let envPath = ProcessInfo.processInfo.environment["CODEXBAR_BIN"], !envPath.isEmpty {
            paths.append(envPath)
        }
        paths.append(contentsOf: [
            "\(home)/.local/bin/codexbar",
            "/opt/homebrew/bin/codexbar",
            "/usr/local/bin/codexbar",
            "/Applications/CodexBar.app/Contents/Helpers/CodexBarCLI",
            "\(home)/Documents/Codex/2026-11-29/investigate-codexbar-cli-integration-for-our/work/codexbar/codexbar",
        ])
        return paths
    }()

    static func resolveCodexBarBinary() -> String? {
        let fm = FileManager.default
        for path in knownCodexBarPaths where fm.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    static func fetchCodexQuota() async -> QuotaFetchResult {
        await fetchProvider(
            kind: .codex,
            providerName: "codex",
            arguments: ["usage", "--provider", "codex", "--format", "json"],
            parser: parseCodexEntry(_:)
        )
    }

    static func fetchAntigravityQuota() async -> QuotaFetchResult {
        // Use official `agy` CLI source first (resolves offline local CSRF issue on Intel macOS).
        let cliResult = await fetchProvider(
            kind: .antigravity,
            providerName: "antigravity",
            arguments: ["usage", "--provider", "antigravity", "--source", "cli", "--format", "json"],
            parser: parseAntigravityEntry(_:)
        )
        if case .live = cliResult {
            return cliResult
        }

        // Fall back to auto source in case local Antigravity app session is available.
        let autoResult = await fetchProvider(
            kind: .antigravity,
            providerName: "antigravity",
            arguments: ["usage", "--provider", "antigravity", "--source", "auto", "--format", "json"],
            parser: parseAntigravityEntry(_:)
        )
        if case .live = autoResult {
            return autoResult
        }
        return cliResult
    }

    private static func fetchProvider(
        kind: AgentKind,
        providerName: String,
        arguments: [String],
        parser: @Sendable (CodexBarEntry) -> QuotaFetchResult
    ) async -> QuotaFetchResult {
        guard let binaryPath = resolveCodexBarBinary() else {
            return classifyFailure(for: kind, reason: "CodexBar CLI not found")
        }

        let output = await runSubprocess(executablePath: binaryPath, arguments: arguments, timeout: 30.0)
        guard let stdoutData = output.stdout, !stdoutData.isEmpty else {
            return classifyFailure(for: kind, reason: output.errorMessage ?? "No response from CodexBar CLI")
        }

        do {
            let decoder = JSONDecoder()
            let entries = try decoder.decode([CodexBarEntry].self, from: stdoutData)
            guard let entry = entries.first(where: { $0.provider == providerName }) ?? entries.first else {
                return classifyFailure(for: kind, reason: "Provider payload missing")
            }
            return parser(entry)
        } catch {
            return classifyFailure(for: kind, reason: "Unable to decode \(providerName) quota payload")
        }
    }

    private static func classifyFailure(for kind: AgentKind, reason: String) -> QuotaFetchResult {
        if ProviderAuthDetector.looksUnauthenticated(diagnostic: reason) || !ProviderAuthDetector.isAuthenticated(for: kind) {
            return .unauthenticated(reason: reason)
        }
        return .error(reason: reason)
    }

    // MARK: - Payload Parsing (Never Reads Credentials/Emails)

    private struct CodexBarEntry: Decodable {
        let provider: String?
        let source: String?
        let diagnostic: String?
        let usage: UsagePayload?
    }

    private struct UsagePayload: Decodable {
        let primary: RateWindow?
        let secondary: RateWindow?
        let extraRateWindows: [ExtraRateWindow]?
    }

    private struct ExtraRateWindow: Decodable {
        let id: String?
        let title: String?
        let window: RateWindow?
        let usageKnown: Bool?
    }

    private struct RateWindow: Decodable {
        let usedPercent: Double?
        let windowMinutes: Int?
        let resetsAt: String?
    }

    private static func parseCodexEntry(_ entry: CodexBarEntry) -> QuotaFetchResult {
        if entry.source == "offline" {
            return classifyFailure(for: .codex, reason: sanitizeDiagnostic(entry.diagnostic) ?? "Codex offline")
        }
        guard let usage = entry.usage, let primary = usage.primary, let primaryUsed = primary.usedPercent else {
            return classifyFailure(for: .codex, reason: sanitizeDiagnostic(entry.diagnostic) ?? "Codex quota unavailable")
        }

        let primaryRemaining = clampPercent(100.0 - primaryUsed)
        let primaryReset = parseValidDate(primary.resetsAt)

        var weeklyRemaining: Double?
        var weeklyReset: Date?
        if let secondary = usage.secondary, let secondaryUsed = secondary.usedPercent {
            weeklyRemaining = clampPercent(100.0 - secondaryUsed)
            weeklyReset = parseValidDate(secondary.resetsAt)
        }

        return .live(
            LiveQuotaData(
                primaryRemainingPercent: primaryRemaining,
                primaryResetsAt: primaryReset,
                weeklyRemainingPercent: weeklyRemaining,
                weeklyResetsAt: weeklyReset,
                fetchedAt: Date()
            )
        )
    }

    private static func parseAntigravityEntry(_ entry: CodexBarEntry) -> QuotaFetchResult {
        if entry.source == "offline" {
            return classifyFailure(for: .antigravity, reason: sanitizeDiagnostic(entry.diagnostic) ?? "Antigravity offline")
        }
        guard let usage = entry.usage else {
            return classifyFailure(for: .antigravity, reason: sanitizeDiagnostic(entry.diagnostic) ?? "Antigravity quota unavailable")
        }

        let extras = usage.extraRateWindows ?? []

        // Prefer Gemini 5-hour window for the primary short-horizon bar & countdown.
        let fiveHourWindow: RateWindow? =
            extras.first(where: { $0.id == "antigravity-quota-summary-gemini-5h" })?.window
            ?? extras.first(where: { $0.window?.windowMinutes == 300 && parseValidDate($0.window?.resetsAt) != nil })?.window
            ?? (usage.primary?.windowMinutes == 300 ? usage.primary : nil)

        // Prefer Gemini weekly window for the weekly quota display.
        let weeklyWindow: RateWindow? =
            extras.first(where: { $0.id == "antigravity-quota-summary-gemini-weekly" })?.window
            ?? (usage.primary?.windowMinutes == 10080 ? usage.primary : nil)
            ?? extras.first(where: { $0.window?.windowMinutes == 10080 && parseValidDate($0.window?.resetsAt) != nil })?.window

        if let fiveHour = fiveHourWindow, let used = fiveHour.usedPercent {
            let weeklyRem = weeklyWindow?.usedPercent.map { clampPercent(100.0 - $0) }
            let weeklyReset = parseValidDate(weeklyWindow?.resetsAt)
            return .live(
                LiveQuotaData(
                    primaryRemainingPercent: clampPercent(100.0 - used),
                    primaryResetsAt: parseValidDate(fiveHour.resetsAt),
                    weeklyRemainingPercent: weeklyRem,
                    weeklyResetsAt: weeklyReset,
                    fetchedAt: Date()
                )
            )
        }

        if let weekly = weeklyWindow, let used = weekly.usedPercent {
            return .live(
                LiveQuotaData(
                    primaryRemainingPercent: clampPercent(100.0 - used),
                    primaryResetsAt: parseValidDate(weekly.resetsAt),
                    weeklyRemainingPercent: clampPercent(100.0 - used),
                    weeklyResetsAt: parseValidDate(weekly.resetsAt),
                    fetchedAt: Date()
                )
            )
        }

        return classifyFailure(for: .antigravity, reason: sanitizeDiagnostic(entry.diagnostic) ?? "Antigravity quota windows missing")
    }

    private static func clampPercent(_ value: Double) -> Double {
        min(max(value, 0.0), 100.0)
    }

    private static func parseValidDate(_ isoString: String?) -> Date? {
        guard let isoString, !isoString.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var date = formatter.date(from: isoString)
        if date == nil {
            formatter.formatOptions = [.withInternetDateTime]
            date = formatter.date(from: isoString)
        }
        // Reject Unix epoch sentinel dates (1970-01-01T00:00:00Z).
        guard let validDate = date, validDate.timeIntervalSince1970 > 1_577_836_800 else {
            return nil
        }
        return validDate
    }

    private static func sanitizeDiagnostic(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(120))
    }

    // MARK: - Non-Blocking Subprocess Runner

    private struct SubprocessOutput: Sendable {
        let stdout: Data?
        let errorMessage: String?
    }

    private static func runSubprocess(
        executablePath: String,
        arguments: [String],
        timeout: TimeInterval
    ) async -> SubprocessOutput {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let result = runSubprocessSync(
                    executablePath: executablePath,
                    arguments: arguments,
                    timeout: timeout
                )
                continuation.resume(returning: result)
            }
        }
    }

    private static func runSubprocessSync(
        executablePath: String,
        arguments: [String],
        timeout: TimeInterval
    ) -> SubprocessOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        // Ensure ~/.local/bin (agy) and standard Homebrew/system paths are on PATH.
        var env = ProcessInfo.processInfo.environment
        let home = NSHomeDirectory()
        let extraPaths = [
            "\(home)/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin",
        ]
        let existingPath = env["PATH"] ?? ""
        let mergedPath = (extraPaths + existingPath.split(separator: ":").map(String.init))
            .reduce(into: [String]()) { acc, dir in
                if !dir.isEmpty && !acc.contains(dir) { acc.append(dir) }
            }
            .joined(separator: ":")
        env["PATH"] = mergedPath
        process.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let semaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            semaphore.signal()
        }

        do {
            try process.run()
        } catch {
            return SubprocessOutput(stdout: nil, errorMessage: "Failed to launch CodexBar CLI")
        }

        let waitResult = semaphore.wait(timeout: .now() + timeout)
        if waitResult == .timedOut {
            process.terminate()
            return SubprocessOutput(stdout: nil, errorMessage: "CodexBar CLI timed out")
        }

        let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        if process.terminationStatus != 0 && data.isEmpty {
            return SubprocessOutput(stdout: nil, errorMessage: "CodexBar CLI exited with status \(process.terminationStatus)")
        }

        return SubprocessOutput(stdout: data, errorMessage: nil)
    }
}

// MARK: - Native Providers (Windows parity: official CLIs only, no direct API calls, no inference)

enum AQMPaths {
    static let home = NSHomeDirectory()
    static let appSupport = home + "/Library/Application Support/AI Quota Monitor"

    static var searchPath: [String] {
        let env = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        return ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.npm-global/bin"] + env
    }

    static func findExecutable(_ name: String, extra: [String] = []) -> String? {
        let fm = FileManager.default
        for dir in searchPath where fm.isExecutableFile(atPath: "\(dir)/\(name)") {
            return "\(dir)/\(name)"
        }
        return extra.first { fm.isExecutableFile(atPath: $0) }
    }

    static func ensureAppSupport() {
        try? FileManager.default.createDirectory(atPath: appSupport, withIntermediateDirectories: true)
    }

    /// Claude probe folder (from claude-probe-path.txt), as configured on Windows.
    static var claudeProbePath: String? {
        guard let raw = try? String(contentsOfFile: appSupport + "/claude-probe-path.txt", encoding: .utf8) else { return nil }
        let path = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : path
    }

    static func environment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = searchPath.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: ":")
        env.removeValue(forKey: "CLAUDECODE")
        env.removeValue(forKey: "CLAUDE_CODE_ENTRYPOINT")
        return env
    }
}

/// Kills a process and all its descendants (children first) so no orphan survives a timeout.
enum ProcessTree {
    static func kill(_ pid: pid_t) {
        guard pid > 0 else { return }
        for child in children(of: pid) { kill(child) }
        Darwin.kill(pid, SIGKILL)
    }

    private static func children(of pid: pid_t) -> [pid_t] {
        var buf = [pid_t](repeating: 0, count: 256)
        let n = proc_listchildpids(pid, &buf, Int32(buf.count * MemoryLayout<pid_t>.size))
        guard n > 0 else { return [] }
        return buf.filter { $0 > 0 && $0 != pid }
    }
}

/// Runs a CLI with a hard deadline, draining stdout/stderr without blocking; kills the tree on timeout.
enum ProcessRunner {
    struct Output { let status: Int32?; let stdout: Data; let stderr: Data } // status nil = timed out / not started

    static func run(_ exe: String, _ args: [String], cwd: String?, timeout: TimeInterval) -> Output {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: exe)
        process.arguments = args
        if let cwd { process.currentDirectoryURL = URL(fileURLWithPath: cwd) }
        process.environment = AQMPaths.environment()
        let out = Pipe(), err = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = out
        process.standardError = err
        do { try process.run() } catch { return Output(status: nil, stdout: Data(), stderr: Data()) }
        let deadline = Date().addingTimeInterval(timeout)
        let fds = [out.fileHandleForReading.fileDescriptor, err.fileHandleForReading.fileDescriptor]
        var data = [Data(), Data()], open = [true, true]
        while open.contains(true) && Date() < deadline {
            for i in 0..<2 where open[i] {
                if let c = readChunk(fd: fds[i], deadline: deadline, maxWait: 0.05) {
                    if c.isEmpty { open[i] = false } else { data[i].append(c) }
                }
            }
        }
        while process.isRunning && Date() < deadline { usleep(20_000) }
        if process.isRunning || open.contains(true) {
            ProcessTree.kill(process.processIdentifier)
            return Output(status: nil, stdout: data[0], stderr: data[1])
        }
        return Output(status: process.terminationStatus, stdout: data[0], stderr: data[1])
    }
}

enum ProviderTimeout {
    static let seconds: TimeInterval = 15

    static func run(_ name: String, _ work: @escaping @Sendable () -> QuotaFetchResult) async -> QuotaFetchResult {
        await withCheckedContinuation { (cont: CheckedContinuation<QuotaFetchResult, Never>) in
            let once = ResumeOnce(cont)
            DispatchQueue.global(qos: .utility).async { once.resume(work()) }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds + 1) {
                once.resume(.error(reason: "\(name) quota request timed out"))
            }
        }
    }

    private final class ResumeOnce: @unchecked Sendable {
        private let lock = NSLock()
        private var cont: CheckedContinuation<QuotaFetchResult, Never>?
        init(_ c: CheckedContinuation<QuotaFetchResult, Never>) { cont = c }
        func resume(_ r: QuotaFetchResult) {
            lock.lock(); let c = cont; cont = nil; lock.unlock()
            c?.resume(returning: r)
        }
    }
}

// MARK: Codex (codex app-server JSON-RPC, existing ChatGPT login)

enum CodexAppServerProvider {
    static func resolveBinary() -> String? {
        if let env = ProcessInfo.processInfo.environment["CODEX_CLI_PATH"], env.hasPrefix("/"),
           FileManager.default.isExecutableFile(atPath: env) { return env }
        return AQMPaths.findExecutable("codex", extra: [
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
            "/Applications/Codex.app/Contents/Resources/codex",
            "\(AQMPaths.home)/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
        ])
    }

    static func fetch() async -> QuotaFetchResult {
        await ProviderTimeout.run("Codex") { read() }
    }

    private static func read() -> QuotaFetchResult {
        guard let bin = resolveBinary() else { return .unauthenticated(reason: "Codex CLI not found") }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: bin)
        process.arguments = ["app-server", "--listen", "stdio://"]
        process.environment = AQMPaths.environment()
        let inPipe = Pipe(), outPipe = Pipe()
        process.standardInput = inPipe
        process.standardOutput = outPipe
        process.standardError = FileHandle.nullDevice
        signal(SIGPIPE, SIG_IGN) // a CLI that dies early must never take the app down
        do { try process.run() } catch { return .error(reason: "Codex CLI could not be started") }
        defer { ProcessTree.kill(process.processIdentifier) }

        let reader = LineReader(fd: outPipe.fileHandleForReading.fileDescriptor)
        let deadline = Date().addingTimeInterval(ProviderTimeout.seconds - 1)
        func send(_ json: String) { try? inPipe.fileHandleForWriting.write(contentsOf: Data((json + "\n").utf8)) }
        func response(_ id: Int) -> [String: Any]? {
            while let line = reader.nextLine(deadline: deadline) {
                guard let obj = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                      (obj["id"] as? Int) == id else { continue }
                return obj
            }
            return nil
        }

        send(#"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"ai_quota_monitor","title":"AI Quota Monitor","version":"0.1.0"}}}"#)
        guard response(1) != nil else { return .error(reason: "Codex quota response could not be read") }
        send(#"{"method":"initialized"}"#)
        send(#"{"id":2,"method":"account/read","params":{"refreshToken":false}}"#)
        guard let acc = response(2) else { return .error(reason: "Codex quota response could not be read") }
        let account = (acc["result"] as? [String: Any])?["account"]
        guard let accountDict = account as? [String: Any] else { return .unauthenticated(reason: "No Codex account signed in") }
        let type = accountDict["type"] as? String ?? ""
        guard type == "chatgpt" || type == "chatgptAuthTokens" else { return .error(reason: "Codex is not signed in with ChatGPT") }

        send(#"{"id":3,"method":"account/rateLimits/read"}"#)
        guard let rl = response(3) else { return .error(reason: "Codex quota response could not be read") }
        if let err = rl["error"] as? [String: Any] {
            let msg = (err["message"] as? String ?? "").lowercased()
            if msg.contains("401") || msg.contains("unauthenticated") { return .unauthenticated(reason: "Codex sign-in expired") }
            return .error(reason: "Codex quota response could not be read")
        }
        let result = rl["result"] as? [String: Any] ?? [:]
        let bucket = ((result["rateLimitsByLimitId"] as? [String: Any])?["codex"] as? [String: Any])
            ?? (result["rateLimits"] as? [String: Any]) ?? [:]
        var session: (Double, Date?)?, weekly: (Double, Date?)?
        for key in ["primary", "secondary"] {
            guard let w = bucket[key] as? [String: Any] else { continue }
            let used = (w["usedPercent"] as? NSNumber)?.doubleValue ?? 0
            let remaining = min(100, max(0, 100 - used))
            let reset = (w["resetsAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
            switch (w["windowDurationMins"] as? NSNumber)?.intValue {
            case 300: session = (remaining, reset)
            case 10080: weekly = (remaining, reset)
            default: break
            }
        }
        guard session != nil || weekly != nil else { return .error(reason: "Codex quota response could not be read") }
        return .live(LiveQuotaData(
            primaryRemainingPercent: session?.0 ?? -1,
            primaryResetsAt: session?.1,
            weeklyRemainingPercent: weekly?.0,
            weeklyResetsAt: weekly?.1,
            fetchedAt: Date(),
            detail: "Codex app-server · ChatGPT account"
        ))
    }
}

/// Blocking line reader over a file descriptor with a deadline.
final class LineReader {
    private let fd: Int32
    private var buffer = Data()
    init(fd: Int32) { self.fd = fd }

    func nextLine(deadline: Date) -> String? {
        while true {
            if let nl = buffer.firstIndex(of: 0x0A) {
                let line = String(decoding: buffer[buffer.startIndex..<nl], as: UTF8.self)
                buffer.removeSubrange(buffer.startIndex...nl)
                return line
            }
            guard let chunk = readChunk(fd: fd, deadline: deadline), !chunk.isEmpty else { return nil }
            buffer.append(chunk)
        }
    }
}

/// Reads available bytes (poll-based). Returns nil on timeout, empty Data on EOF.
func readChunk(fd: Int32, deadline: Date, maxWait: TimeInterval? = nil) -> Data? {
    let remaining = min(deadline.timeIntervalSinceNow, maxWait ?? .infinity)
    guard remaining > 0 else { return nil }
    var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
    let r = poll(&pfd, 1, Int32(remaining * 1000))
    guard r > 0 else { return nil }
    var buf = [UInt8](repeating: 0, count: 65536)
    let n = read(fd, &buf, buf.count)
    return n > 0 ? Data(buf[0..<n]) : Data()
}

// MARK: Antigravity (status-line feed, 10-min /usage cache, official agy CLI)

enum AntigravityAgyProvider {
    static let snapshotLifetime: TimeInterval = 10 * 60
    private static let cache = Cache()

    private final class Cache: @unchecked Sendable {
        let lock = NSLock()
        var usage: LiveQuotaData?
        func get() -> LiveQuotaData? { lock.lock(); defer { lock.unlock() }; return usage }
        func set(_ v: LiveQuotaData) { lock.lock(); usage = v; lock.unlock() }
    }

    static func fetch(force: Bool) async -> QuotaFetchResult {
        await ProviderTimeout.run("Antigravity") { read(force: force) }
    }

    private static func read(force: Bool) -> QuotaFetchResult {
        let now = Date()
        let statusLine = readStatusLine(now: now)
        if !force, let statusLine { return .live(statusLine) }
        if !force, let cached = cache.get(), now.timeIntervalSince(cached.fetchedAt) < snapshotLifetime {
            return .live(dropExpired(cached, now: now))
        }
        guard let agy = AQMPaths.findExecutable("agy") else {
            return .unauthenticated(reason: "Antigravity CLI (agy) not found")
        }
        AQMPaths.ensureAppSupport()
        let run = ProcessRunner.run(agy, ["--settings", #"{"disableSlashCommands":false}"#, "--print-timeout", "12s", "--print", "/usage"],
                                    cwd: AQMPaths.appSupport, timeout: ProviderTimeout.seconds - 1)
        guard let status = run.status else { return .error(reason: "Antigravity quota request timed out") }
        let outData = run.stdout
        if status != 0 {
            let stderr = String(decoding: run.stderr, as: UTF8.self).lowercased()
            if stderr.contains("authentication required") { return .unauthenticated(reason: "Antigravity sign-in required") }
            return .error(reason: "Antigravity quota response could not be read")
        }
        var session: (Double, Date?)?, weekly: (Double, Date?)?
        let iso = ISO8601DateFormatter()
        for line in String(decoding: outData, as: UTF8.self).split(separator: "\n") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard f.count == 4, f[0] == "Gemini Models",
                  let pct = Double(f[2].replacingOccurrences(of: "%", with: "")) else { continue }
            let reset = iso.date(from: f[3]).flatMap { $0 > now ? $0 : nil }
            if f[1] == "Five Hour Limit Remaining" { session = (min(100, max(0, pct)), reset) }
            if f[1] == "Weekly Limit Remaining" { weekly = (min(100, max(0, pct)), reset) }
        }
        guard session != nil || weekly != nil else { return .error(reason: "Antigravity quota response could not be read") }
        let data = LiveQuotaData(
            primaryRemainingPercent: session?.0 ?? -1,
            primaryResetsAt: session?.1,
            weeklyRemainingPercent: weekly?.0,
            weeklyResetsAt: weekly?.1,
            fetchedAt: now,
            modelLabel: statusLine?.modelLabel,
            detail: "Antigravity agy /usage · official CLI"
        )
        cache.set(data)
        return .live(data)
    }

    private static func dropExpired(_ d: LiveQuotaData, now: Date) -> LiveQuotaData {
        let pOK = d.primaryResetsAt.map { $0 > now } ?? true
        let wOK = d.weeklyResetsAt.map { $0 > now } ?? true
        return LiveQuotaData(
            primaryRemainingPercent: pOK ? d.primaryRemainingPercent : -1,
            primaryResetsAt: pOK ? d.primaryResetsAt : nil,
            weeklyRemainingPercent: wOK ? d.weeklyRemainingPercent : nil,
            weeklyResetsAt: wOK ? d.weeklyResetsAt : nil,
            fetchedAt: d.fetchedAt, modelLabel: d.modelLabel, detail: d.detail
        )
    }

    /// antigravity-quota.json written by the user-launched status-line script.
    private static func readStatusLine(now: Date) -> LiveQuotaData? {
        let path = AQMPaths.appSupport + "/antigravity-quota.json"
        guard let data = FileManager.default.contents(atPath: path),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        func date(_ v: Any?) -> Date? { (v as? String).flatMap { iso.date(from: $0) ?? isoPlain.date(from: $0) } }
        guard let captured = date(obj["capturedAt"]), captured <= now.addingTimeInterval(5),
              now.timeIntervalSince(captured) <= snapshotLifetime else { return nil }
        if let cached = cache.get(), captured < cached.fetchedAt { return nil }
        let quota = obj["quota"] as? [String: Any] ?? [:]
        func bucket(_ key: String, maxSeconds: Double) -> (Double, Date?)? {
            guard let b = quota[key] as? [String: Any],
                  let frac = (b["remaining_fraction"] as? NSNumber)?.doubleValue else { return nil }
            var reset = date(b["reset_time"])
            if reset == nil, let s = (b["reset_in_seconds"] as? NSNumber)?.doubleValue {
                reset = captured.addingTimeInterval(min(s, 604_800))
            }
            if let r = reset, r <= now { return nil }
            _ = maxSeconds
            return (min(100, max(0, frac * 100)), reset)
        }
        let s = bucket("gemini-5h", maxSeconds: 18_000), w = bucket("gemini-weekly", maxSeconds: 604_800)
        guard s != nil || w != nil else { return nil }
        let model = obj["model"] as? [String: Any]
        var label = model?["display_name"] as? String
        if let l = label, let effort = model?["effort"] as? String, !effort.isEmpty, !l.hasSuffix(")") {
            label = "\(l) (\(effort.prefix(1).uppercased() + effort.dropFirst()))"
        }
        return LiveQuotaData(
            primaryRemainingPercent: s?.0 ?? -1, primaryResetsAt: s?.1,
            weeklyRemainingPercent: w?.0, weeklyResetsAt: w?.1,
            fetchedAt: captured, modelLabel: label, detail: "Antigravity status line · official CLI"
        )
    }
}

// MARK: Grok (simulation only — no account, no network)

enum GrokSimProvider {
    static func read(now: Date = Date()) -> LiveQuotaData {
        let t = floor(now.timeIntervalSince1970)
        let sessionStart = floor((t + 10_800) / 18_000) * 18_000 - 10_800
        let sessionFrac = (t - sessionStart) / 18_000
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let weekStart = cal.dateInterval(of: .weekOfYear, for: now)!.start // Monday 00:00 UTC
        let weekFrac = now.timeIntervalSince(weekStart) / 604_800
        return LiveQuotaData(
            primaryRemainingPercent: (100 - 64 * sessionFrac).rounded(),
            primaryResetsAt: Date(timeIntervalSince1970: sessionStart + 18_000),
            weeklyRemainingPercent: (100 - 58 * weekFrac).rounded(),
            weeklyResetsAt: weekStart.addingTimeInterval(604_800),
            fetchedAt: now,
            modelLabel: nil,
            detail: "Simulated Grok quota · no account connected"
        )
    }
}

// MARK: Claude Code (local CLI in a pseudo-terminal, /usage screen parsing)

enum ClaudeCLIProvider {
    static func resolveBinary() -> String? {
        if let found = AQMPaths.findExecutable("claude", extra: ["\(AQMPaths.home)/.claude/local/claude"]) {
            return found
        }
        // Claude Desktop's bundled CLI (latest version folder).
        let root = "\(AQMPaths.home)/Library/Application Support/Claude/claude-code"
        let fm = FileManager.default
        let versions = ((try? fm.contentsOfDirectory(atPath: root)) ?? [])
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
        for v in versions {
            for build in (try? fm.contentsOfDirectory(atPath: "\(root)/\(v)")) ?? [] {
                let bin = "\(root)/\(v)/\(build)/claude.app/Contents/MacOS/claude"
                if fm.isExecutableFile(atPath: bin) { return bin }
            }
        }
        return nil
    }

    static func fetch() async -> QuotaFetchResult {
        await ProviderTimeout.run("Claude Code") { read() }
    }

    /// Creates an empty probe folder + claude-probe-path.txt on first run. Trust must still be granted in Claude Code.
    static func prepareProbeIfNeeded() {
        guard AQMPaths.claudeProbePath == nil else { return }
        let dir = AQMPaths.appSupport + "/claude-probe"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? dir.write(toFile: AQMPaths.appSupport + "/claude-probe-path.txt", atomically: true, encoding: .utf8)
    }

    private static func validProbe() -> String? {
        prepareProbeIfNeeded()
        guard let path = AQMPaths.claudeProbePath, path.hasPrefix("/") else { return nil }
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue,
              (try? fm.destinationOfSymbolicLink(atPath: path)) == nil,
              let items = try? fm.contentsOfDirectory(atPath: path),
              items.filter({ $0 != ".DS_Store" }).isEmpty else { return nil }
        return path
    }

    private static func read() -> QuotaFetchResult {
        guard let bin = resolveBinary() else { return .unauthenticated(reason: "Claude Code CLI not found") }
        guard let probe = validProbe() else { return .error(reason: "Claude probe folder missing or not empty") }

        var master: Int32 = -1, slave: Int32 = -1
        var ws = winsize(ws_row: 42, ws_col: 120, ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&master, &slave, nil, nil, &ws) == 0 else { return .error(reason: "Claude Code quota response could not be read") }
        let slaveHandle = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: bin)
        process.arguments = ["--safe-mode", "--strict-mcp-config", "--mcp-config", #"{"mcpServers":{}}"#,
                             "--settings", #"{"remoteControlAtStartup":false}"#]
        process.currentDirectoryURL = URL(fileURLWithPath: probe)
        var env = AQMPaths.environment()
        env["TERM"] = "xterm-256color"
        process.environment = env
        process.standardInput = slaveHandle
        process.standardOutput = slaveHandle
        process.standardError = slaveHandle
        do { try process.run() } catch { close(master); return .error(reason: "Claude Code CLI could not be started") }
        try? slaveHandle.close() // parent copy closed: the master sees EOF as soon as the CLI exits
        defer {
            ProcessTree.kill(process.processIdentifier)
            close(master)
        }
        func write(_ s: String) { _ = s.withCString { Darwin.write(master, $0, strlen($0)) } }

        enum Phase { case starting, completing, reading }
        var phase = Phase.starting
        let screen = TerminalScreen(rows: 42, cols: 120)
        let deadline = Date().addingTimeInterval(ProviderTimeout.seconds - 1)
        var model: String?, effort: String?, subscription = false
        var typedAt = Date.distantFuture
        var session: (Double, Date?)?, weekly: (Double, Date?)?
        var lastOutput = Date()

        while Date() < deadline {
            let chunk = readChunk(fd: master, deadline: deadline, maxWait: 0.1)
            if let chunk, chunk.isEmpty { return .error(reason: "Claude Code CLI exited unexpectedly") }
            if let chunk { screen.feed(chunk); lastOutput = Date() }
            let lines = screen.lines()
            let text = lines.joined(separator: "\n")

            switch phase {
            case .starting:
                if text.contains("Accessing workspace:") {
                    return .unauthenticated(reason: "Trust the probe folder once in Claude Code: \(probe)")
                }
                if text.contains("Select login method") || text.lowercased().contains("not logged in") {
                    return .unauthenticated(reason: "Claude Code CLI not logged in")
                }
                if text.contains("Choose the text style") { return .unauthenticated(reason: "Claude Code CLI setup not completed") }
                if let m = firstMatch(#"(?:Claude )?((?:Opus|Sonnet|Haiku)[^·\n]*?)\s*·\s*Claude (Pro|Max|Ultra|Team|Enterprise)"#, text) {
                    model = m[1].trimmingCharacters(in: .whitespaces); subscription = true
                }
                if let e = firstMatch(#"(low|medium|high|xhigh|max) · /effort"#, text) { effort = e[1] }
                let ready = lines.contains { $0.contains("Claude Code v") }
                    && lines.contains { let t = $0.trimmingCharacters(in: .whitespaces); return t.hasPrefix(">") || t.hasPrefix("❯") }
                if ready {
                    guard subscription else { return .error(reason: "Claude subscription not detected") }
                    write("/usage"); phase = .completing; typedAt = Date()
                }
            case .completing:
                if lines.contains(where: { $0.contains("/usage") && $0.contains("Show session cost") })
                    || Date().timeIntervalSince(typedAt) > 2 {
                    write("\r"); phase = .reading
                }
            case .reading:
                if text.contains("Refreshing usage") { session = nil; weekly = nil; continue }
                for (i, line) in lines.enumerated() {
                    let t = line.trimmingCharacters(in: .whitespaces)
                    guard t == "Current session" || t == "Current week (all models)" else { continue }
                    let window: TimeInterval = t == "Current session" ? 18_000 : 604_800
                    let following = lines[(i + 1)..<min(lines.count, i + 4)]
                    guard let usedLine = following.first(where: { $0.contains("% used") }),
                          let used = firstMatch(#"(\d{1,3})% used"#, usedLine).flatMap({ Double($0[1]) }) else { continue }
                    let reset = following.first(where: { $0.contains("Resets") }).flatMap { parseReset($0, window: window) }
                    let value = (min(100, max(0, 100 - used)), reset)
                    if window == 18_000 { session = value } else { weekly = value }
                }
                if session != nil, Date().timeIntervalSince(lastOutput) >= 0.5 {
                    let label = model.map { m in
                        guard let e = effort, !m.hasSuffix("(\(e))") else { return m }
                        return "\(m) (\(e.prefix(1).uppercased() + e.dropFirst()))"
                    }
                    return .live(LiveQuotaData(
                        primaryRemainingPercent: session!.0, primaryResetsAt: session!.1,
                        weeklyRemainingPercent: weekly?.0, weeklyResetsAt: weekly?.1,
                        fetchedAt: Date(), modelLabel: label,
                        detail: "Claude Code /usage · local CLI session"
                    ))
                }
            }
        }
        return .error(reason: "Claude Code quota request timed out")
    }

    static func firstMatch(_ pattern: String, _ text: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            Range(m.range(at: i), in: text).map { String(text[$0]) } ?? ""
        }
    }

    /// "Resets [Mon D[, | at]] h[:mm]am|pm (Zone/IANA)" → UTC Date.
    static func parseReset(_ line: String, window: TimeInterval, now: Date = Date()) -> Date? {
        guard let m = firstMatch(#"Resets\s+(?:([A-Z][a-z]{2})\s+(\d{1,2})(?:,|\s+at)?\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)\s*\(([^)]+)\)"#, line),
              let tz = TimeZone(identifier: m[6]), var hour = Int(m[3]) else { return nil }
        let minute = Int(m[4]) ?? 0
        if m[5] == "pm" && hour < 12 { hour += 12 }
        if m[5] == "am" && hour == 12 { hour = 0 }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        var comps = cal.dateComponents([.year, .month, .day], from: now)
        var date: Date?
        if !m[1].isEmpty, let day = Int(m[2]) {
            let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
            guard let mi = months.firstIndex(of: m[1]) else { return nil }
            if comps.month == 12 && mi == 0 { comps.year! += 1 }
            comps.month = mi + 1; comps.day = day; comps.hour = hour; comps.minute = minute
            date = cal.date(from: comps)
        } else {
            comps.hour = hour; comps.minute = minute
            date = cal.date(from: comps)
            if let d = date, d <= now { date = cal.date(byAdding: .day, value: 1, to: d) }
        }
        guard let d = date, d > now, d.timeIntervalSince(now) <= window + 120 else { return nil }
        return d
    }
}

/// Minimal VT screen emulator (CR, LF, BS, TAB, CSI H f A B C D G d J K, scrolling; OSC ignored).
final class TerminalScreen {
    private let rows: Int, cols: Int
    private var grid: [[Character]]
    private var r = 0, c = 0
    private var pending = Data()
    private enum State { case normal, esc, csi, osc, oscEsc, charset }
    private var state = State.normal
    private var params = ""

    init(rows: Int, cols: Int) {
        self.rows = rows; self.cols = cols
        grid = Array(repeating: Array(repeating: " ", count: cols), count: rows)
    }

    func lines() -> [String] {
        grid.map { String($0.filter { $0 != "\u{0}" }).replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) }
    }

    func feed(_ data: Data) {
        pending.append(data)
        var text: String?
        for cut in 0...min(3, pending.count) {
            if let s = String(data: pending.dropLast(cut), encoding: .utf8) {
                text = s; pending = Data(pending.suffix(cut)); break
            }
        }
        guard let text else { pending.removeAll(); return }
        for ch in text { process(ch) }
    }

    private func newline() {
        if r == rows - 1 { grid.removeFirst(); grid.append(Array(repeating: " ", count: cols)) } else { r += 1 }
    }

    private func process(_ ch: Character) {
        switch state {
        case .normal:
            switch ch {
            case "\u{1B}": state = .esc
            case "\r": c = 0
            case "\n", "\r\n": if ch == "\r\n" { c = 0 }; newline()
            case "\u{08}": c = max(0, c - 1)
            case "\t": c = min(cols - 1, (c / 8 + 1) * 8)
            default:
                guard let scalar = ch.unicodeScalars.first, scalar.value >= 0x20 else { return }
                if c >= cols { c = 0; newline() }
                grid[r][c] = ch
                c += 1
                if scalar.properties.isEmojiPresentation, c < cols { grid[r][c] = "\u{0}"; c += 1 }
            }
        case .esc:
            switch ch {
            case "[": state = .csi; params = ""
            case "]": state = .osc
            case "(", ")": state = .charset
            default: state = .normal
            }
        case .charset: state = .normal
        case .osc:
            if ch == "\u{07}" { state = .normal } else if ch == "\u{1B}" { state = .oscEsc }
        case .oscEsc: state = ch == "\\" ? .normal : .osc
        case .csi:
            if let a = ch.asciiValue, a >= 0x40, a <= 0x7E { csi(ch); state = .normal } else { params.append(ch) }
        }
    }

    private func csi(_ final: Character) {
        if params.hasPrefix("?") || params.hasPrefix(">") || params.hasPrefix("=") { return }
        let p = params.split(separator: ";", omittingEmptySubsequences: false).map { Int($0) ?? 0 }
        func arg(_ i: Int, _ d: Int) -> Int { i < p.count && p[i] > 0 ? p[i] : d }
        let blank = Array(repeating: Character(" "), count: cols)
        switch final {
        case "H", "f": r = min(rows - 1, arg(0, 1) - 1); c = min(cols - 1, arg(1, 1) - 1)
        case "A": r = max(0, r - arg(0, 1))
        case "B": r = min(rows - 1, r + arg(0, 1))
        case "C": c = min(cols - 1, c + arg(0, 1))
        case "D": c = max(0, c - arg(0, 1))
        case "G": c = min(cols - 1, arg(0, 1) - 1)
        case "d": r = min(rows - 1, arg(0, 1) - 1)
        case "J":
            switch p.first ?? 0 {
            case 0: for x in min(c, cols)..<cols { grid[r][x] = " " }; for y in (r + 1)..<rows { grid[y] = blank }
            case 1: for y in 0..<r { grid[y] = blank }; for x in 0...min(c, cols - 1) { grid[r][x] = " " }
            default: grid = Array(repeating: blank, count: rows)
            }
        case "K":
            switch p.first ?? 0 {
            case 0: for x in min(c, cols)..<cols { grid[r][x] = " " }
            case 1: for x in 0...min(c, cols - 1) { grid[r][x] = " " }
            default: grid[r] = blank
            }
        default: break
        }
    }
}

// MARK: - Passive Activity Monitor (FSEvents on session folders — no network, no CLI)

@MainActor
final class ActivityMonitor {
    static let activeWindow: TimeInterval = 25
    private(set) var lastWrite: [AgentKind: Date] = [:]
    private var streams: [(FSEventStreamRef, AgentKind, String)] = []
    private var probeFolderName: String?

    /// Idempotent: watches any session folder that now exists (agents installed after launch are picked up).
    func start() {
        let home = AQMPaths.home
        probeFolderName = AQMPaths.claudeProbePath.map { path in
            String(path.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) && $0.isASCII ? Character($0) : "-" }).lowercased()
        }
        var dirs: [(AgentKind, String)] = [(.claudeCode, "\(home)/.claude/projects"), (.codex, "\(home)/.codex/sessions")]
        for base in ["antigravity", "antigravity-cli"] {
            for sub in ["conversations", "brain"] { dirs.append((.antigravity, "\(home)/.gemini/\(base)/\(sub)")) }
        }
        for (kind, dir) in dirs where !streams.contains(where: { $0.2 == dir }) && FileManager.default.fileExists(atPath: dir) {
            watch(dir, kind: kind)
        }
    }

    func isActive(_ kind: AgentKind, now: Date = Date()) -> Bool {
        guard let t = lastWrite[kind] else { return false }
        return now.timeIntervalSince(t) < Self.activeWindow
    }

    fileprivate func handle(paths: [String], root: String, kind: AgentKind) {
        let relevant = paths.contains { path in
            guard kind == .claudeCode, let probe = probeFolderName else { return true }
            let rel = path.hasPrefix(root + "/") ? String(path.dropFirst(root.count + 1)) : path
            return !rel.lowercased().hasPrefix(probe)
        }
        if relevant { lastWrite[kind] = Date() }
    }

    private func watch(_ dir: String, kind: AgentKind) {
        let box = Unmanaged.passRetained(WatchBox(monitor: self, kind: kind, root: dir))
        var ctx = FSEventStreamContext(version: 0, info: box.toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let box = Unmanaged<WatchBox>.fromOpaque(info).takeUnretainedValue()
            let array = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            let list = Array(array.prefix(count))
            MainActor.assumeIsolated {
                box.monitor?.handle(paths: list, root: box.root, kind: box.kind)
            }
        }
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer)
        guard let stream = FSEventStreamCreate(nil, callback, &ctx, [dir] as CFArray,
                                               FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.5, flags) else {
            box.release(); return
        }
        FSEventStreamSetDispatchQueue(stream, DispatchQueue.main)
        FSEventStreamStart(stream)
        streams.append((stream, kind, dir))
    }

    private final class WatchBox {
        weak var monitor: ActivityMonitor?
        let kind: AgentKind, root: String
        init(monitor: ActivityMonitor, kind: AgentKind, root: String) { self.monitor = monitor; self.kind = kind; self.root = root }
    }
}
