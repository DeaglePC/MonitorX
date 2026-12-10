import Foundation
import Observation
#if APPSTORE
import AppKit
#endif

enum AgentKind: String, CaseIterable, Codable, Identifiable, Hashable {
    case antigravity
    case claude
    case codex
    case gemini

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .antigravity: "Antigravity"
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .gemini: "Gemini CLI"
        }
    }
}

enum TokenPeriod: String, CaseIterable, Identifiable {
    case today, week, month, all
    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: L("Today")
        case .week: L("7D")
        case .month: L("30D")
        case .all: L("All")
        }
    }

    var dayCount: Int? {
        switch self {
        case .today: 1
        case .week: 7
        case .month: 30
        case .all: nil
        }
    }
}

enum TokenChartMetric: String, CaseIterable, Identifiable {
    case tokens, cost, turns
    var id: String { rawValue }

    var title: String {
        switch self {
        case .tokens: L("Tokens")
        case .cost: L("Cost")
        case .turns: L("Turns")
        }
    }
}

enum TokenCurrency: String, CaseIterable, Identifiable {
    case usd, cny
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .usd: "$"
        case .cny: "¥"
        }
    }

    var rateFromUSD: Double {
        switch self {
        case .usd: 1.0
        case .cny: 7.25
        }
    }

    func format(_ usd: Double) -> String {
        let value = max(0, usd) * rateFromUSD
        if value < 0.01 && value > 0 { return "\(symbol)<0.01" }
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.usesGroupingSeparator = true
        nf.locale = Locale(identifier: "en_US_POSIX")
        if value >= 1000 {
            nf.maximumFractionDigits = 0
            nf.minimumFractionDigits = 0
        } else if value >= 100 {
            nf.maximumFractionDigits = 1
            nf.minimumFractionDigits = 1
        } else {
            nf.maximumFractionDigits = 2
            nf.minimumFractionDigits = 2
        }
        return symbol + (nf.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value))
    }
}

/// Normalized per-million-token USD API pricing for equivalent cost & cache-savings estimation.
enum ModelPricing {
    struct Rate {
        let inputPerM: Double
        let outputPerM: Double
        let cacheReadPerM: Double
        let cacheWritePerM: Double
    }

    static func rate(for model: String, agent: AgentKind) -> Rate {
        let m = model.lowercased()
        // Anthropic Claude family
        if m.contains("opus") {
            return Rate(inputPerM: 15.0, outputPerM: 75.0, cacheReadPerM: 1.5, cacheWritePerM: 18.75)
        }
        if m.contains("sonnet") {
            return Rate(inputPerM: 3.0, outputPerM: 15.0, cacheReadPerM: 0.30, cacheWritePerM: 3.75)
        }
        if m.contains("haiku") {
            return Rate(inputPerM: 0.80, outputPerM: 4.0, cacheReadPerM: 0.08, cacheWritePerM: 1.0)
        }
        // Google Gemini / Antigravity family
        if m.contains("neon") || m.contains("pro") || m.contains("ultra") {
            return Rate(inputPerM: 1.25, outputPerM: 10.0, cacheReadPerM: 0.3125, cacheWritePerM: 1.25)
        }
        if m.contains("carbon") || m.contains("hydrogen") || m.contains("argon") || m.contains("flash") {
            return Rate(inputPerM: 0.30, outputPerM: 2.50, cacheReadPerM: 0.075, cacheWritePerM: 0.30)
        }
        // OpenAI GPT / Codex family
        if m.contains("mini") || m.contains("nano") {
            return Rate(inputPerM: 0.40, outputPerM: 1.60, cacheReadPerM: 0.10, cacheWritePerM: 0.40)
        }
        if m.contains("gpt") || m.contains("o3") || m.contains("o4") || m.contains("codex") {
            return Rate(inputPerM: 2.50, outputPerM: 10.0, cacheReadPerM: 0.625, cacheWritePerM: 2.50)
        }
        // Fallback by agent
        switch agent {
        case .claude: return Rate(inputPerM: 3.0, outputPerM: 15.0, cacheReadPerM: 0.30, cacheWritePerM: 3.75)
        case .codex: return Rate(inputPerM: 2.50, outputPerM: 10.0, cacheReadPerM: 0.625, cacheWritePerM: 2.50)
        case .antigravity: return Rate(inputPerM: 1.25, outputPerM: 10.0, cacheReadPerM: 0.3125, cacheWritePerM: 1.25)
        case .gemini: return Rate(inputPerM: 0.30, outputPerM: 2.50, cacheReadPerM: 0.075, cacheWritePerM: 0.30)
        }
    }

    static func costUSD(model: String, agent: AgentKind, input: Int64, output: Int64, cacheRead: Int64, cacheWrite: Int64) -> (cost: Double, cacheSaved: Double) {
        let r = rate(for: model, agent: agent)
        let perM = 1_000_000.0
        let cost = (Double(input) * r.inputPerM
                    + Double(output) * r.outputPerM
                    + Double(cacheRead) * r.cacheReadPerM
                    + Double(cacheWrite) * r.cacheWritePerM) / perM
        // Money saved by reading from prompt cache instead of paying fresh input price.
        let saved = max(0, Double(cacheRead) * (r.inputPerM - r.cacheReadPerM) / perM)
        return (cost, saved)
    }
}

struct TokenBreakdown: Codable, Hashable {
    var input: Int64 = 0
    var output: Int64 = 0
    var cacheRead: Int64 = 0
    var cacheWrite: Int64 = 0
    var requests: Int = 0
    var sessions: Int = 0
    var costUSD: Double = 0
    var cacheSavedUSD: Double = 0

    var cacheTotal: Int64 { cacheRead + cacheWrite }
    var total: Int64 { input + output + cacheRead + cacheWrite }
    var totalInputContext: Int64 { input + cacheRead + cacheWrite }

    /// Share of input context served from cache (0...1).
    var cacheHitRate: Double {
        let denom = totalInputContext
        return denom > 0 ? Double(cacheRead) / Double(denom) : 0
    }

    mutating func add(_ other: TokenBreakdown) {
        input += other.input
        output += other.output
        cacheRead += other.cacheRead
        cacheWrite += other.cacheWrite
        requests += other.requests
        sessions += other.sessions
        costUSD += other.costUSD
        cacheSavedUSD += other.cacheSavedUSD
    }
}

struct ModelTokenSummary: Identifiable, Hashable {
    let model: String
    let agent: AgentKind
    let tokens: TokenBreakdown
    var id: String { "\(agent.rawValue):\(model)" }
}

struct AgentTokenSummary: Identifiable, Hashable {
    let agent: AgentKind
    let tokens: TokenBreakdown
    let models: [ModelTokenSummary]
    var id: AgentKind { agent }
}

struct TrendBucket: Identifiable, Hashable {
    let key: String
    let label: String
    let fullLabel: String
    let date: Date
    let tokens: Int64
    let costUSD: Double
    let turns: Int
    let byAgentTokens: [AgentKind: Int64]
    let byAgentCost: [AgentKind: Double]
    let byAgentTurns: [AgentKind: Int]
    var id: String { key }

    func value(for metric: TokenChartMetric) -> Double {
        switch metric {
        case .tokens: Double(tokens)
        case .cost: costUSD
        case .turns: Double(turns)
        }
    }

    func agentValue(_ agent: AgentKind, for metric: TokenChartMetric) -> Double {
        switch metric {
        case .tokens: Double(byAgentTokens[agent] ?? 0)
        case .cost: byAgentCost[agent] ?? 0
        case .turns: Double(byAgentTurns[agent] ?? 0)
        }
    }
}

struct HeatmapDay: Identifiable, Hashable {
    let dayKey: String
    let date: Date
    let tokens: Int64
    let costUSD: Double
    let turns: Int
    var id: String { dayKey }

    func value(for metric: TokenChartMetric) -> Double {
        switch metric {
        case .tokens: Double(tokens)
        case .cost: costUSD
        case .turns: Double(turns)
        }
    }
}

struct SessionTokenSummary: Identifiable, Hashable {
    let id: String
    let agent: AgentKind
    let label: String
    let primaryModel: String
    let lastActive: Date
    let tokens: TokenBreakdown
}

struct AgentTokenReport {
    let period: TokenPeriod
    let filterAgent: AgentKind?
    let total: TokenBreakdown
    let agents: [AgentTokenSummary]
    let models: [ModelTokenSummary]
    let sessions: [SessionTokenSummary]
    let trend: [TrendBucket]
    let heatmap: [HeatmapDay]
    let activeDays: Int
    let availableAgents: [AgentKind]
}

/// Fast, incremental local log scanner for Antigravity, Claude Code, Codex, and Gemini CLI.
enum AgentTokenScanner {
    struct CachedCounts: Codable, Hashable {
        var input: Int64 = 0
        var output: Int64 = 0
        var cacheRead: Int64 = 0
        var cacheWrite: Int64 = 0
        var requests: Int = 0

        mutating func add(input: Int64, output: Int64, cacheRead: Int64, cacheWrite: Int64, requests: Int = 1) {
            self.input += max(0, input)
            self.output += max(0, output)
            self.cacheRead += max(0, cacheRead)
            self.cacheWrite += max(0, cacheWrite)
            self.requests += max(0, requests)
        }
    }

    struct CachedFileSummary: Codable {
        let mtime: Double
        let size: UInt64
        let agent: AgentKind
        let sessionKey: String
        let sessionLabel: String
        /// hourKey ("yyyy-MM-dd-HH" in local time) -> modelName -> counts
        let hourlyByModel: [String: [String: CachedCounts]]
    }

    struct DiskCache: Codable {
        var version: Int = 2
        var files: [String: CachedFileSummary] = [:]
    }

    struct Sources {
        var claudeRoots: [URL]
        var codexRoots: [URL]
        var antigravityRoots: [URL]
        var geminiRoots: [URL]
        var cacheURL: URL?

        static func standard(environment: [String: String] = ProcessInfo.processInfo.environment) -> Sources {
            let fm = FileManager.default
            let home = fm.homeDirectoryForCurrentUser
            let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? home.appendingPathComponent("Library/Application Support")

            let claudeDir = environment["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0) }
                ?? home.appendingPathComponent(".claude")
            let codexDir = environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
                ?? home.appendingPathComponent(".codex")

            var agyRoots = [
                home.appendingPathComponent(".gemini/antigravity/brain"),
                home.appendingPathComponent(".gemini/antigravity-cli/brain"),
                home.appendingPathComponent(".gemini/antigravity-ide/brain"),
            ]
            let orcaSessions = appSupport.appendingPathComponent("orca/agy-sessions")
            if let children = try? fm.contentsOfDirectory(at: orcaSessions, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
                for child in children {
                    let brain = child.appendingPathComponent("brain")
                    if fm.fileExists(atPath: brain.path) { agyRoots.append(brain) }
                }
            }

            let cacheDir = appSupport.appendingPathComponent("MonitorX")
            return Sources(
                claudeRoots: [claudeDir.appendingPathComponent("projects")],
                codexRoots: [
                    codexDir.appendingPathComponent("sessions"),
                    codexDir.appendingPathComponent("archived_sessions"),
                ],
                antigravityRoots: agyRoots,
                geminiRoots: [home.appendingPathComponent(".gemini/tmp")],
                cacheURL: cacheDir.appendingPathComponent("agent-tokens-cache-v2.json")
            )
        }
    }

    private struct CandidateFile {
        let url: URL
        let agent: AgentKind
        let sessionKey: String
        let sessionLabel: String
        let mtime: Double
        let size: UInt64
    }

    /// Scans all configured agent directories, reusing cached per-file summaries when (mtime, size) matches.
    static func scan(sources: Sources = .standard()) -> [CachedFileSummary] {
        var cache = loadCache(sources.cacheURL)
        let candidates = discoverFiles(sources: sources)
        var nextFiles: [String: CachedFileSummary] = [:]
        var results: [CachedFileSummary] = []
        results.reserveCapacity(candidates.count)
        var dirty = false

        for candidate in candidates {
            let path = candidate.url.path
            if let cached = cache.files[path],
               cached.size == candidate.size,
               abs(cached.mtime - candidate.mtime) < 0.001,
               cached.agent == candidate.agent {
                nextFiles[path] = cached
                results.append(cached)
                continue
            }
            let hourly = parseFile(candidate)
            let summary = CachedFileSummary(
                mtime: candidate.mtime,
                size: candidate.size,
                agent: candidate.agent,
                sessionKey: candidate.sessionKey,
                sessionLabel: candidate.sessionLabel,
                hourlyByModel: hourly
            )
            nextFiles[path] = summary
            results.append(summary)
            dirty = true
        }

        if dirty || nextFiles.count != cache.files.count {
            cache.files = nextFiles
            saveCache(cache, to: sources.cacheURL)
        }
        return results
    }

    static func aggregate(
        _ summaries: [CachedFileSummary],
        period: TokenPeriod,
        filterAgent: AgentKind? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> AgentTokenReport {
        let todayStart = calendar.startOfDay(for: now)
        let cutoffDayKey: String? = period.dayCount.flatMap { days in
            guard let start = calendar.date(byAdding: .day, value: -(days - 1), to: todayStart) else { return nil }
            return dayKey(for: start, calendar: calendar)
        }

        // Determine all agents that have any tokens in this period (before single-agent filter)
        var availableSet = Set<AgentKind>()

        var totalBreakdown = TokenBreakdown()
        var agentTotals: [AgentKind: TokenBreakdown] = [:]
        var agentModels: [AgentKind: [String: TokenBreakdown]] = [:]
        var agentSessions: [AgentKind: Set<String>] = [:]
        var allSessions = Set<String>()
        var sessionEntries: [SessionTokenSummary] = []

        // Trend accumulators (hourKey for .today, dayKey for .week/.month/.all)
        var trendTokens: [String: [AgentKind: Int64]] = [:]
        var trendCost: [String: [AgentKind: Double]] = [:]
        var trendTurns: [String: [AgentKind: Int]] = [:]

        // Heatmap accumulators (always dayKey across full history for current filterAgent)
        var heatmapTokens: [String: Int64] = [:]
        var heatmapCost: [String: Double] = [:]
        var heatmapTurns: [String: Int] = [:]
        var activeDaysInPeriod = Set<String>()

        for file in summaries {
            // Track availability across the selected period
            var fileHasInPeriod = false
            for (hKey, models) in file.hourlyByModel {
                let dKey = String(hKey.prefix(10))
                if let cutoffDayKey, dKey < cutoffDayKey { continue }
                for counts in models.values {
                    if counts.input + counts.output + counts.cacheRead + counts.cacheWrite > 0 {
                        fileHasInPeriod = true
                        break
                    }
                }
                if fileHasInPeriod { break }
            }
            if fileHasInPeriod { availableSet.insert(file.agent) }

            if let filterAgent, file.agent != filterAgent { continue }

            var filePeriodBreakdown = TokenBreakdown()
            var fileModelTotals: [String: Int64] = [:]

            for (hKey, models) in file.hourlyByModel {
                let dKey = String(hKey.prefix(10))
                let inPeriod = cutoffDayKey.map { dKey >= $0 } ?? true

                for (model, counts) in models {
                    let rowTotal = counts.input + counts.output + counts.cacheRead + counts.cacheWrite
                    guard rowTotal > 0 else { continue }
                    let (cost, saved) = ModelPricing.costUSD(
                        model: model, agent: file.agent,
                        input: counts.input, output: counts.output,
                        cacheRead: counts.cacheRead, cacheWrite: counts.cacheWrite
                    )

                    // Always feed heatmap (within current agent filter)
                    heatmapTokens[dKey, default: 0] += rowTotal
                    heatmapCost[dKey, default: 0] += cost
                    heatmapTurns[dKey, default: 0] += counts.requests

                    guard inPeriod else { continue }
                    activeDaysInPeriod.insert(dKey)

                    let delta = TokenBreakdown(
                        input: counts.input,
                        output: counts.output,
                        cacheRead: counts.cacheRead,
                        cacheWrite: counts.cacheWrite,
                        requests: counts.requests,
                        sessions: 0,
                        costUSD: cost,
                        cacheSavedUSD: saved
                    )
                    totalBreakdown.add(delta)
                    agentTotals[file.agent, default: TokenBreakdown()].add(delta)
                    agentModels[file.agent, default: [:]][model, default: TokenBreakdown()].add(delta)
                    filePeriodBreakdown.add(delta)
                    fileModelTotals[model, default: 0] += rowTotal

                    let bucketKey = (period == .today) ? hKey : dKey
                    trendTokens[bucketKey, default: [:]][file.agent, default: 0] += rowTotal
                    trendCost[bucketKey, default: [:]][file.agent, default: 0] += cost
                    trendTurns[bucketKey, default: [:]][file.agent, default: 0] += counts.requests
                }
            }

            if filePeriodBreakdown.total > 0 {
                let uniqueSession = "\(file.agent.rawValue):\(file.sessionKey)"
                agentSessions[file.agent, default: []].insert(uniqueSession)
                allSessions.insert(uniqueSession)
                filePeriodBreakdown.sessions = 1
                let primaryModel = fileModelTotals.max { $0.value < $1.value }?.key ?? "unknown"
                sessionEntries.append(SessionTokenSummary(
                    id: uniqueSession,
                    agent: file.agent,
                    label: file.sessionLabel,
                    primaryModel: primaryModel,
                    lastActive: Date(timeIntervalSince1970: file.mtime),
                    tokens: filePeriodBreakdown
                ))
            }
        }

        totalBreakdown.sessions = allSessions.count

        let agents: [AgentTokenSummary] = AgentKind.allCases.compactMap { agent in
            guard var breakdown = agentTotals[agent], breakdown.total > 0 else { return nil }
            breakdown.sessions = agentSessions[agent]?.count ?? 0
            let models = (agentModels[agent] ?? [:])
                .map { ModelTokenSummary(model: $0.key, agent: agent, tokens: $0.value) }
                .sorted { $0.tokens.total > $1.tokens.total }
            return AgentTokenSummary(agent: agent, tokens: breakdown, models: models)
        }.sorted { $0.tokens.total > $1.tokens.total }

        let allModels = agents.flatMap(\.models).sorted { $0.tokens.total > $1.tokens.total }
        sessionEntries.sort { $0.lastActive > $1.lastActive }

        // Build Trend Buckets
        let trendBuckets: [TrendBucket]
        if period == .today {
            let todayKey = dayKey(for: todayStart, calendar: calendar)
            trendBuckets = (0..<24).compactMap { hour -> TrendBucket? in
                guard let date = calendar.date(byAdding: .hour, value: hour, to: todayStart) else { return nil }
                let hKey = String(format: "%@-%02d", todayKey, hour)
                let tMap = trendTokens[hKey] ?? [:]
                let cMap = trendCost[hKey] ?? [:]
                let rMap = trendTurns[hKey] ?? [:]
                return TrendBucket(
                    key: hKey,
                    label: String(format: "%02d", hour),
                    fullLabel: String(format: "%02d:00 – %02d:59", hour, hour),
                    date: date,
                    tokens: tMap.values.reduce(0, +),
                    costUSD: cMap.values.reduce(0, +),
                    turns: rMap.values.reduce(0, +),
                    byAgentTokens: tMap,
                    byAgentCost: cMap,
                    byAgentTurns: rMap
                )
            }
        } else {
            let days = period.dayCount ?? 30
            trendBuckets = (0..<days).compactMap { offset -> TrendBucket? in
                guard let date = calendar.date(byAdding: .day, value: -(days - 1 - offset), to: todayStart) else { return nil }
                let dKey = dayKey(for: date, calendar: calendar)
                let tMap = trendTokens[dKey] ?? [:]
                let cMap = trendCost[dKey] ?? [:]
                let rMap = trendTurns[dKey] ?? [:]
                return TrendBucket(
                    key: dKey,
                    label: shortDayLabel(date),
                    fullLabel: dKey,
                    date: date,
                    tokens: tMap.values.reduce(0, +),
                    costUSD: cMap.values.reduce(0, +),
                    turns: rMap.values.reduce(0, +),
                    byAgentTokens: tMap,
                    byAgentCost: cMap,
                    byAgentTurns: rMap
                )
            }
        }

        // Build Heatmap (full 52 weeks = 364 days so wide windows render a true 1-year GitHub-style heatmap)
        let heatmapDaysCount = 364
        let heatmap: [HeatmapDay] = (0..<heatmapDaysCount).compactMap { offset -> HeatmapDay? in
            guard let date = calendar.date(byAdding: .day, value: -(heatmapDaysCount - 1 - offset), to: todayStart) else { return nil }
            let dKey = dayKey(for: date, calendar: calendar)
            return HeatmapDay(
                dayKey: dKey,
                date: date,
                tokens: heatmapTokens[dKey] ?? 0,
                costUSD: heatmapCost[dKey] ?? 0,
                turns: heatmapTurns[dKey] ?? 0
            )
        }

        let availableAgents = AgentKind.allCases.filter { availableSet.contains($0) }

        return AgentTokenReport(
            period: period,
            filterAgent: filterAgent,
            total: totalBreakdown,
            agents: agents,
            models: allModels,
            sessions: Array(sessionEntries.prefix(30)),
            trend: trendBuckets,
            heatmap: heatmap,
            activeDays: activeDaysInPeriod.count,
            availableAgents: availableAgents
        )
    }

    // MARK: - Discovery

    private static func discoverFiles(sources: Sources) -> [CandidateFile] {
        let fm = FileManager.default
        var results: [CandidateFile] = []

        func fileInfo(_ url: URL) -> (Double, UInt64)? {
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey]),
                  values.isRegularFile == true,
                  let mtime = values.contentModificationDate?.timeIntervalSince1970,
                  let size = values.fileSize, size > 0 else { return nil }
            return (mtime, UInt64(size))
        }

        // 1. Claude Code: ~/.claude/projects/<encoded-project>/<session>.jsonl
        for root in sources.claudeRoots where fm.fileExists(atPath: root.path) {
            if let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey], options: [.skipsPackageDescendants]) {
                for case let url as URL in enumerator where url.pathExtension == "jsonl" && !url.lastPathComponent.hasPrefix(".") {
                    if let (mtime, size) = fileInfo(url) {
                        let projectDir = url.deletingLastPathComponent().lastPathComponent
                        let label = cleanProjectLabel(projectDir) ?? String(url.deletingPathExtension().lastPathComponent.prefix(8))
                        results.append(CandidateFile(
                            url: url, agent: .claude,
                            sessionKey: url.deletingPathExtension().lastPathComponent,
                            sessionLabel: label, mtime: mtime, size: size
                        ))
                    }
                }
            }
        }

        // 2. Codex: ~/.codex/sessions/**/*.jsonl & archived_sessions/**/*.jsonl
        for root in sources.codexRoots where fm.fileExists(atPath: root.path) {
            if let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
                for case let url as URL in enumerator where url.pathExtension == "jsonl" && !url.lastPathComponent.hasPrefix(".") {
                    if let (mtime, size) = fileInfo(url) {
                        let base = url.deletingPathExtension().lastPathComponent
                        let shortId = base.split(separator: "-").last.map(String.init) ?? String(base.prefix(8))
                        results.append(CandidateFile(
                            url: url, agent: .codex,
                            sessionKey: base,
                            sessionLabel: "codex-\(shortId.prefix(8))",
                            mtime: mtime, size: size
                        ))
                    }
                }
            }
        }

        // 3. Antigravity: <brain>/<conv_id>/.system_generated/logs/transcript.jsonl
        var agyByConv: [String: CandidateFile] = [:]
        for rawRoot in sources.antigravityRoots where fm.fileExists(atPath: rawRoot.path) {
            let brainSub = rawRoot.appendingPathComponent("brain")
            let root = fm.fileExists(atPath: brainSub.path) ? brainSub : rawRoot
            // Also handle direct single conversation folder selection
            let directTranscript = root.appendingPathComponent(".system_generated/logs/transcript.jsonl")
            if let (mtime, size) = fileInfo(directTranscript) {
                let convId = root.lastPathComponent
                agyByConv[convId] = CandidateFile(
                    url: directTranscript, agent: .antigravity,
                    sessionKey: convId, sessionLabel: "agy-\(convId.prefix(8))",
                    mtime: mtime, size: size
                )
            }
            guard let convDirs = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { continue }
            for convDir in convDirs {
                let transcript = convDir.appendingPathComponent(".system_generated/logs/transcript.jsonl")
                if let (mtime, size) = fileInfo(transcript) {
                    let convId = convDir.lastPathComponent
                    let candidate = CandidateFile(
                        url: transcript, agent: .antigravity,
                        sessionKey: convId,
                        sessionLabel: "agy-\(convId.prefix(8))",
                        mtime: mtime, size: size
                    )
                    if let existing = agyByConv[convId], existing.size >= candidate.size { continue }
                    agyByConv[convId] = candidate
                }
            }
        }
        results.append(contentsOf: agyByConv.values)

        // 4. Gemini CLI: ~/.gemini/tmp/<project>/chats/session-*.json
        for root in sources.geminiRoots where fm.fileExists(atPath: root.path) {
            if let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
                for case let url as URL in enumerator {
                    guard url.pathExtension == "json",
                          url.lastPathComponent.hasPrefix("session-"),
                          url.deletingLastPathComponent().lastPathComponent == "chats" else { continue }
                    if let (mtime, size) = fileInfo(url), size <= 20 * 1024 * 1024 {
                        let proj = url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
                        results.append(CandidateFile(
                            url: url, agent: .gemini,
                            sessionKey: url.deletingPathExtension().lastPathComponent,
                            sessionLabel: proj.isEmpty ? "gemini" : proj,
                            mtime: mtime, size: size
                        ))
                    }
                }
            }
        }

        return results
    }

    private static func cleanProjectLabel(_ encoded: String) -> String? {
        let parts = encoded.split(separator: "-").filter { !$0.isEmpty }
        guard let last = parts.last, !last.isEmpty else { return nil }
        return String(last)
    }

    // MARK: - Per-Agent Parsers

    private static func parseFile(_ file: CandidateFile) -> [String: [String: CachedCounts]] {
        let fallbackHour = hourKey(for: Date(timeIntervalSince1970: file.mtime))
        switch file.agent {
        case .claude: return parseClaudeFile(file.url, fallbackHour: fallbackHour)
        case .codex: return parseCodexFile(file.url, fallbackHour: fallbackHour)
        case .antigravity: return parseAntigravityFile(file.url, fallbackHour: fallbackHour)
        case .gemini: return parseGeminiFile(file.url, fallbackHour: fallbackHour)
        }
    }

    /// Claude Code JSONL: deduplicate streaming chunks by (message.id, requestId), keeping the final/largest output_tokens.
    static func parseClaudeFile(_ url: URL, fallbackHour: String) -> [String: [String: CachedCounts]] {
        struct Entry {
            let hour: String
            let model: String
            let input: Int64
            let output: Int64
            let cacheRead: Int64
            let cacheWrite: Int64
        }
        var deduped: [String: Entry] = [:]
        var anonymous: [Entry] = []
        let needleUsage = Array("\"usage\"".utf8)
        let needleTokens = Array("input_tokens".utf8)

        streamLines(at: url) { lineData in
            guard containsBytes(lineData, needle: needleUsage),
                  containsBytes(lineData, needle: needleTokens),
                  let root = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                  let msg = root["message"] as? [String: Any],
                  let usage = msg["usage"] as? [String: Any] else { return }

            let input = int64(usage["input_tokens"])
            let output = int64(usage["output_tokens"])
            let cacheRead = int64(usage["cache_read_input_tokens"])
            let cacheWrite = int64(usage["cache_creation_input_tokens"])
            guard input + output + cacheRead + cacheWrite > 0 else { return }

            let model = normalizeModel(msg["model"] as? String)
            let hour = (root["timestamp"] as? String).flatMap { hourKeyFromISO8601($0) } ?? fallbackHour
            let entry = Entry(hour: hour, model: model, input: input, output: output, cacheRead: cacheRead, cacheWrite: cacheWrite)

            let msgId = msg["id"] as? String
            let reqId = root["requestId"] as? String
            if let key = makeDedupKey(msgId, reqId) {
                if let prev = deduped[key] {
                    if entry.output >= prev.output { deduped[key] = entry }
                } else {
                    deduped[key] = entry
                }
            } else {
                anonymous.append(entry)
            }
        }

        var result: [String: [String: CachedCounts]] = [:]
        for entry in deduped.values {
            result[entry.hour, default: [:]][entry.model, default: CachedCounts()].add(
                input: entry.input, output: entry.output, cacheRead: entry.cacheRead, cacheWrite: entry.cacheWrite
            )
        }
        for entry in anonymous {
            result[entry.hour, default: [:]][entry.model, default: CachedCounts()].add(
                input: entry.input, output: entry.output, cacheRead: entry.cacheRead, cacheWrite: entry.cacheWrite
            )
        }
        return result
    }

    /// Codex JSONL: tracks `turn_context` model and computes exact deltas from cumulative `total_token_usage`.
    static func parseCodexFile(_ url: URL, fallbackHour: String) -> [String: [String: CachedCounts]] {
        var result: [String: [String: CachedCounts]] = [:]
        var currentModel = "codex"
        var prevInput: Int64 = 0
        var prevCached: Int64 = 0
        var prevCacheWrite: Int64 = 0
        var prevOutput: Int64 = 0
        var hasPrevious = false

        let needleToken = Array("\"token_count\"".utf8)
        let needleTurn = Array("\"turn_context\"".utf8)

        streamLines(at: url) { lineData in
            let isToken = containsBytes(lineData, needle: needleToken)
            let isTurn = !isToken && containsBytes(lineData, needle: needleTurn)
            guard isToken || isTurn,
                  let root = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else { return }

            let type = root["type"] as? String
            if type == "turn_context", let payload = root["payload"] as? [String: Any],
               let model = payload["model"] as? String, !model.isEmpty {
                currentModel = normalizeModel(model)
                return
            }

            guard type == "event_msg",
                  let payload = root["payload"] as? [String: Any],
                  payload["type"] as? String == "token_count",
                  let info = payload["info"] as? [String: Any] else { return }

            let hour = (root["timestamp"] as? String).flatMap { hourKeyFromISO8601($0) } ?? fallbackHour

            if let total = info["total_token_usage"] as? [String: Any] {
                let curInput = int64(total["input_tokens"])
                let curCached = int64(total["cached_input_tokens"])
                let curCacheWrite = int64(total["cache_write_input_tokens"])
                let curOutput = int64(total["output_tokens"])
                let curSum = curInput + curOutput
                let prevSum = prevInput + prevOutput

                var dInput: Int64 = 0
                var dCached: Int64 = 0
                var dCacheWrite: Int64 = 0
                var dOutput: Int64 = 0

                if !hasPrevious {
                    dInput = curInput
                    dCached = curCached
                    dCacheWrite = curCacheWrite
                    dOutput = curOutput
                    hasPrevious = true
                } else if curSum > prevSum {
                    dInput = max(0, curInput - prevInput)
                    dCached = max(0, curCached - prevCached)
                    dCacheWrite = max(0, curCacheWrite - prevCacheWrite)
                    dOutput = max(0, curOutput - prevOutput)
                } else if curSum < prevSum, let last = info["last_token_usage"] as? [String: Any] {
                    dInput = int64(last["input_tokens"])
                    dCached = int64(last["cached_input_tokens"])
                    dCacheWrite = int64(last["cache_write_input_tokens"])
                    dOutput = int64(last["output_tokens"])
                } else {
                    return
                }

                prevInput = curInput
                prevCached = curCached
                prevCacheWrite = curCacheWrite
                prevOutput = curOutput

                let uncachedInput = max(0, dInput - dCached - dCacheWrite)
                guard uncachedInput + dCached + dCacheWrite + dOutput > 0 else { return }
                result[hour, default: [:]][currentModel, default: CachedCounts()].add(
                    input: uncachedInput, output: dOutput, cacheRead: dCached, cacheWrite: dCacheWrite
                )
            } else if let last = info["last_token_usage"] as? [String: Any] {
                let dInput = int64(last["input_tokens"])
                let dCached = int64(last["cached_input_tokens"])
                let dCacheWrite = int64(last["cache_write_input_tokens"])
                let dOutput = int64(last["output_tokens"])
                let uncachedInput = max(0, dInput - dCached - dCacheWrite)
                guard uncachedInput + dCached + dCacheWrite + dOutput > 0 else { return }
                result[hour, default: [:]][currentModel, default: CachedCounts()].add(
                    input: uncachedInput, output: dOutput, cacheRead: dCached, cacheWrite: dCacheWrite
                )
            }
        }

        return result
    }

    /// Antigravity transcript.jsonl: `input_tokens` (uncached), `cache_read_tokens`, `output_tokens`, deduplicated by `step_index`.
    static func parseAntigravityFile(_ url: URL, fallbackHour: String) -> [String: [String: CachedCounts]] {
        var result: [String: [String: CachedCounts]] = [:]
        var seenSteps = Set<Int>()
        let needleInput = Array("\"input_tokens\"".utf8)
        let needleOutput = Array("\"output_tokens\"".utf8)

        streamLines(at: url) { lineData in
            guard containsBytes(lineData, needle: needleInput) || containsBytes(lineData, needle: needleOutput),
                  let root = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else { return }

            if let step = root["step_index"] as? Int {
                if !seenSteps.insert(step).inserted { return }
            }
            let input = int64(root["input_tokens"])
            let cacheRead = int64(root["cache_read_tokens"])
            let cacheWrite = int64(root["cache_write_tokens"])
            let output = int64(root["output_tokens"])
            guard input + cacheRead + cacheWrite + output > 0 else { return }

            let model = normalizeModel(root["model"] as? String ?? "antigravity")
            let hour = (root["created_at"] as? String).flatMap { hourKeyFromISO8601($0) } ?? fallbackHour
            result[hour, default: [:]][model, default: CachedCounts()].add(
                input: input, output: output, cacheRead: cacheRead, cacheWrite: cacheWrite
            )
        }
        return result
    }

    /// Gemini CLI session-*.json: messages[].tokens { input, output, cached, thoughts, tool, total }.
    static func parseGeminiFile(_ url: URL, fallbackHour: String) -> [String: [String: CachedCounts]] {
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let messages = root["messages"] as? [[String: Any]] else { return [:] }

        var result: [String: [String: CachedCounts]] = [:]
        for msg in messages {
            guard let tokens = msg["tokens"] as? [String: Any] else { continue }
            let rawInput = int64(tokens["input"])
            let cached = int64(tokens["cached"])
            let output = int64(tokens["output"]) + int64(tokens["thoughts"])
            let uncachedInput = max(0, rawInput - cached)
            guard uncachedInput + cached + output > 0 else { continue }

            let model = normalizeModel(msg["model"] as? String ?? "gemini")
            let hour = (msg["timestamp"] as? String).flatMap { hourKeyFromISO8601($0) } ?? fallbackHour
            result[hour, default: [:]][model, default: CachedCounts()].add(
                input: uncachedInput, output: output, cacheRead: cached, cacheWrite: 0
            )
        }
        return result
    }

    // MARK: - Streaming & Helpers

    private static func streamLines(at url: URL, maxLineBytes: Int = 8 * 1024 * 1024, onLine: (Data) -> Void) {
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { return }
        defer { close(fd) }

        let chunkSize = 256 * 1024
        var chunk = [UInt8](repeating: 0, count: chunkSize)
        var pending = Data()
        pending.reserveCapacity(64 * 1024)
        var skippingOversized = false

        while true {
            let n = read(fd, &chunk, chunkSize)
            if n <= 0 { break }
            var start = 0
            for i in 0..<n where chunk[i] == 0x0A {
                if skippingOversized {
                    skippingOversized = false
                } else {
                    let sliceLen = i - start
                    if pending.isEmpty {
                        if sliceLen > 0 {
                            let line = chunk.withUnsafeBytes { raw in
                                Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: raw.baseAddress!.advanced(by: start)),
                                     count: sliceLen, deallocator: .none)
                            }
                            onLine(line)
                        }
                    } else {
                        if pending.count + sliceLen <= maxLineBytes {
                            pending.append(contentsOf: chunk[start..<i])
                            onLine(pending)
                        }
                        pending.removeAll(keepingCapacity: true)
                    }
                }
                start = i + 1
            }
            if start < n && !skippingOversized {
                let tailLen = n - start
                if pending.count + tailLen > maxLineBytes {
                    pending.removeAll(keepingCapacity: false)
                    skippingOversized = true
                } else {
                    pending.append(contentsOf: chunk[start..<n])
                }
            }
        }
        if !skippingOversized && !pending.isEmpty {
            onLine(pending)
        }
    }

    private static func containsBytes(_ haystack: Data, needle: [UInt8]) -> Bool {
        guard !needle.isEmpty, haystack.count >= needle.count else { return false }
        return haystack.withUnsafeBytes { hayPtr in
            needle.withUnsafeBytes { needlePtr in
                memmem(hayPtr.baseAddress, haystack.count, needlePtr.baseAddress, needle.count) != nil
            }
        }
    }

    private static func int64(_ value: Any?) -> Int64 {
        if let n = value as? Int64 { return max(0, n) }
        if let n = value as? Int { return max(0, Int64(n)) }
        if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { return max(0, n.int64Value) }
        return 0
    }

    private static func makeDedupKey(_ a: String?, _ b: String?) -> String? {
        switch (a, b) {
        case let (x?, y?) where !x.isEmpty && !y.isEmpty: return "\(x)|\(y)"
        case let (x?, _) where !x.isEmpty: return x
        case let (_, y?) where !y.isEmpty: return y
        default: return nil
        }
    }

    private static func normalizeModel(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return "unknown" }
        return raw
    }

    /// Fast UTC ISO-8601 timestamp -> local "yyyy-MM-dd-HH" key.
    static func hourKeyFromISO8601(_ text: String, calendar: Calendar = .current) -> String? {
        let bytes = Array(text.utf8)
        guard bytes.count >= 19,
              bytes[4] == UInt8(ascii: "-"), bytes[7] == UInt8(ascii: "-"),
              bytes[10] == UInt8(ascii: "T") || bytes[10] == UInt8(ascii: " "),
              bytes[13] == UInt8(ascii: ":"), bytes[16] == UInt8(ascii: ":") else { return nil }

        func parseInt(_ offset: Int, _ length: Int) -> Int? {
            var v = 0
            for i in offset..<(offset + length) {
                let c = bytes[i]
                guard c >= UInt8(ascii: "0"), c <= UInt8(ascii: "9") else { return nil }
                v = v * 10 + Int(c - UInt8(ascii: "0"))
            }
            return v
        }

        guard let year = parseInt(0, 4),
              let month = parseInt(5, 2), (1...12).contains(month),
              let day = parseInt(8, 2), (1...31).contains(day),
              let hour = parseInt(11, 2), (0...23).contains(hour),
              let minute = parseInt(14, 2), (0...59).contains(minute),
              let second = parseInt(17, 2), (0...60).contains(second) else { return nil }

        var tzOffsetSeconds = 0
        var i = 19
        if i < bytes.count && bytes[i] == UInt8(ascii: ".") {
            i += 1
            while i < bytes.count && bytes[i] >= UInt8(ascii: "0") && bytes[i] <= UInt8(ascii: "9") { i += 1 }
        }
        if i < bytes.count {
            if bytes[i] == UInt8(ascii: "Z") || bytes[i] == UInt8(ascii: "z") {
                tzOffsetSeconds = 0
            } else if bytes[i] == UInt8(ascii: "+") || bytes[i] == UInt8(ascii: "-") {
                let sign = bytes[i] == UInt8(ascii: "+") ? 1 : -1
                if i + 6 <= bytes.count, bytes[i + 3] == UInt8(ascii: ":"),
                   let th = parseInt(i + 1, 2), let tm = parseInt(i + 4, 2) {
                    tzOffsetSeconds = sign * (th * 3600 + tm * 60)
                }
            }
        }

        var tmStruct = tm()
        tmStruct.tm_year = Int32(year - 1900)
        tmStruct.tm_mon = Int32(month - 1)
        tmStruct.tm_mday = Int32(day)
        tmStruct.tm_hour = Int32(hour)
        tmStruct.tm_min = Int32(minute)
        tmStruct.tm_sec = Int32(second)
        let utcSeconds = TimeInterval(timegm(&tmStruct)) - TimeInterval(tzOffsetSeconds)
        return hourKey(for: Date(timeIntervalSince1970: utcSeconds), calendar: calendar)
    }

    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1)
    }

    static func hourKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day, .hour], from: date)
        return String(format: "%04d-%02d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1, comps.hour ?? 0)
    }

    private static func shortDayLabel(_ date: Date) -> String {
        let comps = Calendar.current.dateComponents([.month, .day], from: date)
        return "\(comps.month ?? 1)/\(comps.day ?? 1)"
    }

    private static func loadCache(_ url: URL?) -> DiskCache {
        guard let url, let data = try? Data(contentsOf: url),
              let cache = try? JSONDecoder().decode(DiskCache.self, from: data),
              cache.version == 2 else { return DiskCache() }
        return cache
    }

    private static func saveCache(_ cache: DiskCache, to url: URL?) {
        guard let url else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(cache) {
            try? data.write(to: url, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }
}

#if APPSTORE
struct GrantedTokenFolder: Codable, Identifiable, Hashable {
    let id: String
    let agent: AgentKind
    let displayName: String
    let bookmarkData: Data
}

/// Sandboxed App Store folder-grant manager. Only scans directories explicitly selected via NSOpenPanel.
final class AgentTokenFolderAccess {
    private let defaults: UserDefaults
    private let storageKey = "agentTokenFolderBookmarks"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var folders: [GrantedTokenFolder] {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([GrantedTokenFolder].self, from: data) else { return [] }
        return decoded
    }

    private func save(_ list: [GrantedTokenFolder]) {
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: storageKey)
        }
    }

    func choose(for agent: AgentKind) -> Bool {
        let alert = NSAlert()
        alert.messageText = L("Connect log folder")
        alert.informativeText = L("Choose your local %@ log folder. MonitorX reads only token counts locally and never accesses login credentials or uploads conversation content. You can disconnect at any time.", agent.displayName)
        alert.addButton(withTitle: L("Choose Folder"))
        alert.addButton(withTitle: L("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return false }

        let panel = NSOpenPanel()
        panel.title = L("Connect log folder")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        guard panel.runModal() == .OK, let url = panel.url else { return false }

        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let bookmark = try url.bookmarkData(
                options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            let label = Self.folderDisplayName(for: url)
            var current = folders
            let entry = GrantedTokenFolder(id: UUID().uuidString, agent: agent, displayName: label, bookmarkData: bookmark)
            // Replace duplicate same-agent same-folder grant cleanly
            current.removeAll { $0.agent == agent && $0.displayName == label }
            current.append(entry)
            save(current)
            return true
        } catch {
            return false
        }
    }

    func disconnect(id: String) {
        var current = folders
        current.removeAll { $0.id == id }
        save(current)
    }

    func disconnectAll() {
        defaults.removeObject(forKey: storageKey)
    }

    /// Resolves all user-granted security-scoped bookmarks and scans only those directories.
    func scanGrantedFolders() -> [AgentTokenScanner.CachedFileSummary] {
        let grants = folders
        guard !grants.isEmpty else { return [] }

        var scopedURLs: [URL] = []
        var claude: [URL] = []
        var codex: [URL] = []
        var antigravity: [URL] = []
        var gemini: [URL] = []

        for grant in grants {
            var stale = false
            guard let url = try? URL(
                resolvingBookmarkData: grant.bookmarkData,
                options: [.withSecurityScope, .withoutUI],
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            ), !stale, url.startAccessingSecurityScopedResource() else { continue }
            scopedURLs.append(url)
            switch grant.agent {
            case .claude: claude.append(url)
            case .codex: codex.append(url)
            case .antigravity: antigravity.append(url)
            case .gemini: gemini.append(url)
            }
        }
        defer { scopedURLs.forEach { $0.stopAccessingSecurityScopedResource() } }

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let cacheURL = appSupport?.appendingPathComponent("MonitorX/agent-tokens-cache-v2.json")
        let sources = AgentTokenScanner.Sources(
            claudeRoots: claude,
            codexRoots: codex,
            antigravityRoots: antigravity,
            geminiRoots: gemini,
            cacheURL: cacheURL
        )
        return AgentTokenScanner.scan(sources: sources)
    }

    private static func folderDisplayName(for url: URL) -> String {
        let parent = url.deletingLastPathComponent().lastPathComponent
        let leaf = url.lastPathComponent
        return parent.isEmpty || parent == "/" ? leaf : "\(parent)/\(leaf)"
    }
}
#endif

/// Generates deterministic in-memory sample token data for App Store demo preview (never written to disk).
enum AgentTokenDemoData {
    static func make(now: Date = Date(), calendar: Calendar = .current) -> [AgentTokenScanner.CachedFileSummary] {
        let todayStart = calendar.startOfDay(for: now)
        var list: [AgentTokenScanner.CachedFileSummary] = []

        let specs: [(AgentKind, String, String, Int64, Int64, Int64, Int64)] = [
            (.antigravity, "MonitorX", "gemini-4-neon-high", 680_000, 92_000, 7_400_000, 0),
            (.claude, "api-server", "claude-opus-5-5", 120_000, 84_000, 5_600_000, 420_000),
            (.codex, "web-client", "gpt-6.2-sol", 340_000, 48_000, 3_900_000, 0),
            (.gemini, "cli-tools", "gemini-3-flash-preview", 210_000, 34_000, 820_000, 0),
        ]

        for (sIdx, spec) in specs.enumerated() {
            var hourly: [String: [String: AgentTokenScanner.CachedCounts]] = [:]
            // Populate active days across recent 90 days for realistic trend + heatmap
            for dayOffset in 0..<90 {
                let hash = (dayOffset * 37 + sIdx * 13) % 11
                if dayOffset > 6 && hash < 4 { continue }
                guard let dayDate = calendar.date(byAdding: .day, value: -dayOffset, to: todayStart) else { continue }
                let hours = dayOffset == 0 ? [9, 10, 11, 14, 15, 16, 19, 20] : [10, 15]
                for hr in hours {
                    guard let hDate = calendar.date(byAdding: .hour, value: hr, to: dayDate) else { continue }
                    if hDate > now { continue }
                    let key = AgentTokenScanner.hourKey(for: hDate, calendar: calendar)
                    let scale = Double((dayOffset + hr + sIdx) % 4 + 1) * 0.45
                    let counts = AgentTokenScanner.CachedCounts(
                        input: Int64(Double(spec.3) * scale),
                        output: Int64(Double(spec.4) * scale),
                        cacheRead: Int64(Double(spec.5) * scale),
                        cacheWrite: Int64(Double(spec.6) * scale),
                        requests: max(2, Int(8 * scale))
                    )
                    hourly[key, default: [:]][spec.2] = counts
                }
            }
            list.append(AgentTokenScanner.CachedFileSummary(
                mtime: now.timeIntervalSince1970 - Double(sIdx * 1800),
                size: 4096,
                agent: spec.0,
                sessionKey: "demo-\(spec.0.rawValue)",
                sessionLabel: spec.1,
                hourlyByModel: hourly
            ))
        }
        return list
    }
}

@Observable
final class AgentTokenMonitor {
    var selectedPeriod: TokenPeriod = .week {
        didSet {
            UserDefaults.standard.set(selectedPeriod.rawValue, forKey: "tokenSelectedPeriod")
            rebuildReport()
        }
    }
    var selectedAgent: AgentKind? = nil {
        didSet { rebuildReport() }
    }
    var selectedMetric: TokenChartMetric = .tokens {
        didSet { UserDefaults.standard.set(selectedMetric.rawValue, forKey: "tokenSelectedMetric") }
    }
    var currency: TokenCurrency = .usd {
        didSet { UserDefaults.standard.set(currency.rawValue, forKey: "tokenCurrency") }
    }

    var report = AgentTokenReport(period: .week, filterAgent: nil, total: TokenBreakdown(), agents: [], models: [], sessions: [], trend: [], heatmap: [], activeDays: 0, availableAgents: [])
    var todayReport = AgentTokenReport(period: .today, filterAgent: nil, total: TokenBreakdown(), agents: [], models: [], sessions: [], trend: [], heatmap: [], activeDays: 0, availableAgents: [])
    var updatedAt: Date?
    var isScanning = false

    #if APPSTORE
    @ObservationIgnored private let folderAccess = AgentTokenFolderAccess()
    var grantedFolders: [GrantedTokenFolder] = []
    var isDemoMode = false
    var hasConnectedFolders: Bool { !grantedFolders.isEmpty }
    #endif

    @ObservationIgnored private var summaries: [AgentTokenScanner.CachedFileSummary] = []
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var enabled = false
    @ObservationIgnored private var lastScan = Date.distantPast

    init() {
        let d = UserDefaults.standard
        if let raw = d.string(forKey: "tokenSelectedPeriod"), let p = TokenPeriod(rawValue: raw) {
            selectedPeriod = p
        }
        if let raw = d.string(forKey: "tokenSelectedMetric"), let m = TokenChartMetric(rawValue: raw) {
            selectedMetric = m
        }
        if let raw = d.string(forKey: "tokenCurrency"), let c = TokenCurrency(rawValue: raw) {
            currency = c
        } else {
            currency = Localizer.shared.resolvedCode.hasPrefix("zh") ? .cny : .usd
        }
        #if APPSTORE
        grantedFolders = folderAccess.folders
        #endif
    }

    #if APPSTORE
    func connectFolder(for agent: AgentKind) {
        guard folderAccess.choose(for: agent) else { return }
        grantedFolders = folderAccess.folders
        isDemoMode = false
        selectedAgent = nil
        refresh(force: true)
    }

    func disconnectFolder(_ id: String) {
        folderAccess.disconnect(id: id)
        grantedFolders = folderAccess.folders
        if grantedFolders.isEmpty {
            summaries = []
            updatedAt = nil
            selectedAgent = nil
            rebuildReport()
        } else {
            refresh(force: true)
        }
    }

    func disconnectAllFolders() {
        folderAccess.disconnectAll()
        grantedFolders = []
        isDemoMode = false
        summaries = []
        updatedAt = nil
        selectedAgent = nil
        rebuildReport()
    }

    func setDemoMode(_ on: Bool) {
        isDemoMode = on
        selectedAgent = nil
        if on {
            loadDemo(summaries: AgentTokenDemoData.make())
        } else if grantedFolders.isEmpty {
            summaries = []
            updatedAt = nil
            rebuildReport()
        } else {
            refresh(force: true)
        }
    }
    #endif

    func setEnabled(_ on: Bool) {
        guard enabled != on else { return }
        enabled = on
        timer?.invalidate()
        timer = nil
        if on {
            refresh(force: summaries.isEmpty)
            timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                self?.refresh(force: false)
            }
        }
    }

    func shutdown() { setEnabled(false) }

    func refresh(force: Bool = true) {
        #if APPSTORE
        guard !isDemoMode else { return }
        grantedFolders = folderAccess.folders
        guard !grantedFolders.isEmpty else {
            summaries = []
            updatedAt = nil
            rebuildReport()
            return
        }
        #endif
        guard !isScanning else { return }
        guard force || Date().timeIntervalSince(lastScan) >= 30 else { return }
        isScanning = true
        lastScan = Date()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            #if APPSTORE
            let scanned = self?.folderAccess.scanGrantedFolders() ?? []
            #else
            let scanned = AgentTokenScanner.scan()
            #endif
            DispatchQueue.main.async {
                guard let self else { return }
                #if APPSTORE
                if self.isDemoMode { self.isScanning = false; return }
                #endif
                self.summaries = scanned
                self.updatedAt = Date()
                self.isScanning = false
                self.rebuildReport()
            }
        }
    }

    func loadDemo(summaries: [AgentTokenScanner.CachedFileSummary], now: Date = Date()) {
        self.summaries = summaries
        self.updatedAt = now
        self.report = AgentTokenScanner.aggregate(summaries, period: selectedPeriod, filterAgent: selectedAgent, now: now)
        self.todayReport = AgentTokenScanner.aggregate(summaries, period: .today, filterAgent: nil, now: now)
    }

    private func rebuildReport() {
        report = AgentTokenScanner.aggregate(summaries, period: selectedPeriod, filterAgent: selectedAgent)
        todayReport = AgentTokenScanner.aggregate(summaries, period: .today, filterAgent: nil)
    }
}
