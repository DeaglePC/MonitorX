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
    case tokens, cost, speed, turns
    var id: String { rawValue }

    var title: String {
        switch self {
        case .tokens: L("Tokens")
        case .cost: L("Cost")
        case .speed: L("Speed")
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
        if m.contains("opus") {
            return Rate(inputPerM: 15.0, outputPerM: 75.0, cacheReadPerM: 1.5, cacheWritePerM: 18.75)
        }
        if m.contains("sonnet") {
            return Rate(inputPerM: 3.0, outputPerM: 15.0, cacheReadPerM: 0.30, cacheWritePerM: 3.75)
        }
        if m.contains("haiku") {
            return Rate(inputPerM: 0.80, outputPerM: 4.0, cacheReadPerM: 0.08, cacheWritePerM: 1.0)
        }
        if m.contains("neon") || m.contains("pro") || m.contains("ultra") {
            return Rate(inputPerM: 1.25, outputPerM: 10.0, cacheReadPerM: 0.3125, cacheWritePerM: 1.25)
        }
        if m.contains("carbon") || m.contains("hydrogen") || m.contains("argon") || m.contains("flash") {
            return Rate(inputPerM: 0.30, outputPerM: 2.50, cacheReadPerM: 0.075, cacheWritePerM: 0.30)
        }
        if m.contains("mini") || m.contains("nano") {
            return Rate(inputPerM: 0.40, outputPerM: 1.60, cacheReadPerM: 0.10, cacheWritePerM: 0.40)
        }
        if m.contains("gpt") || m.contains("o3") || m.contains("o4") || m.contains("codex") {
            return Rate(inputPerM: 2.50, outputPerM: 10.0, cacheReadPerM: 0.625, cacheWritePerM: 2.50)
        }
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
    var timedOutput: Int64 = 0
    var durationSeconds: Double = 0
    var peakTokensPerSec: Double = 0

    var cacheTotal: Int64 { cacheRead + cacheWrite }
    var total: Int64 { input + output + cacheRead + cacheWrite }
    var totalInputContext: Int64 { input + cacheRead + cacheWrite }

    var cacheHitRate: Double {
        let denom = totalInputContext
        return denom > 0 ? Double(cacheRead) / Double(denom) : 0
    }

    /// Weighted average output generation speed (tokens per second) across timed turns.
    var avgTokensPerSec: Double? {
        guard durationSeconds > 0, timedOutput > 0 else { return nil }
        return Double(timedOutput) / durationSeconds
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
        timedOutput += other.timedOutput
        durationSeconds += other.durationSeconds
        if other.peakTokensPerSec > peakTokensPerSec {
            peakTokensPerSec = other.peakTokensPerSec
        }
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
    let activeCount: Int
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
    let avgTokensPerSec: Double
    let byAgentTokens: [AgentKind: Int64]
    let byAgentCost: [AgentKind: Double]
    let byAgentTurns: [AgentKind: Int]
    let byAgentSpeed: [AgentKind: Double]
    var id: String { key }

    func value(for metric: TokenChartMetric) -> Double {
        switch metric {
        case .tokens: Double(tokens)
        case .cost: costUSD
        case .speed: avgTokensPerSec
        case .turns: Double(turns)
        }
    }

    func agentValue(_ agent: AgentKind, for metric: TokenChartMetric) -> Double {
        switch metric {
        case .tokens: Double(byAgentTokens[agent] ?? 0)
        case .cost: byAgentCost[agent] ?? 0
        case .speed: byAgentSpeed[agent] ?? 0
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
    let avgTokensPerSec: Double
    var id: String { dayKey }

    func value(for metric: TokenChartMetric) -> Double {
        switch metric {
        case .tokens: Double(tokens)
        case .cost: costUSD
        case .speed: avgTokensPerSec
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
    let isActive: Bool
    let latestTokensPerSec: Double?
    let tokens: TokenBreakdown
}

struct AgentTokenReport {
    let period: TokenPeriod
    let filterAgent: AgentKind?
    let total: TokenBreakdown
    let agents: [AgentTokenSummary]
    let models: [ModelTokenSummary]
    let sessions: [SessionTokenSummary]
    let activeSessions: [SessionTokenSummary]
    let trend: [TrendBucket]
    let heatmap: [HeatmapDay]
    let activeDays: Int
    let availableAgents: [AgentKind]
}

/// Fast, incremental local log scanner for Antigravity, Claude Code, Codex, and Gemini CLI.
enum AgentTokenScanner {
    /// A session modified within this window is treated as actively running.
    static let liveWindowSeconds: TimeInterval = 120

    struct CachedCounts: Codable, Hashable {
        var input: Int64 = 0
        var output: Int64 = 0
        var cacheRead: Int64 = 0
        var cacheWrite: Int64 = 0
        var requests: Int = 0
        var timedOutput: Int64 = 0
        var durationSeconds: Double = 0
        var peakTokensPerSec: Double = 0

        mutating func add(input: Int64, output: Int64, cacheRead: Int64, cacheWrite: Int64, requests: Int = 1) {
            self.input += max(0, input)
            self.output += max(0, output)
            self.cacheRead += max(0, cacheRead)
            self.cacheWrite += max(0, cacheWrite)
            self.requests += max(0, requests)
        }

        @discardableResult
        mutating func recordSpeed(output: Int64, duration: Double) -> Double? {
            guard output > 0, duration.isFinite, duration >= 0.25, duration <= 300 else { return nil }
            let tps = Double(output) / duration
            guard tps.isFinite, tps >= 1.0, tps <= 1200.0 else { return nil }
            timedOutput += output
            durationSeconds += duration
            if tps > peakTokensPerSec { peakTokensPerSec = tps }
            return tps
        }
    }

    struct CachedFileSummary: Codable {
        let mtime: Double
        let size: UInt64
        let agent: AgentKind
        let sessionKey: String
        let sessionLabel: String
        let latestTokensPerSec: Double?
        let latestTurnTimestamp: Double?
        /// hourKey ("yyyy-MM-dd-HH" in local time) -> modelName -> counts
        let hourlyByModel: [String: [String: CachedCounts]]
    }

    struct DiskCache: Codable {
        var version: Int = 3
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
                cacheURL: cacheDir.appendingPathComponent("agent-tokens-cache-v3.json")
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

    struct ParsedFile {
        var hourlyByModel: [String: [String: CachedCounts]] = [:]
        var latestTokensPerSec: Double?
        var latestTurnTimestamp: Double?
    }

    private static let cacheLock = NSLock()
    private static var memoryCache: [URL: DiskCache] = [:]

    /// Scans all configured agent directories, reusing in-memory and disk per-file summaries when (mtime, size) matches.
    static func scan(sources: Sources = .standard()) -> [CachedFileSummary] {
        scanWithStatus(sources: sources).summaries
    }

    static func scanWithStatus(sources: Sources = .standard()) -> (summaries: [CachedFileSummary], changed: Bool) {
        var cache: DiskCache = {
            guard let cacheURL = sources.cacheURL else { return loadCache(nil) }
            cacheLock.lock()
            let cached = memoryCache[cacheURL]
            cacheLock.unlock()
            if let cached { return cached }
            let loaded = loadCache(cacheURL)
            cacheLock.lock()
            memoryCache[cacheURL] = loaded
            cacheLock.unlock()
            return loaded
        }()
        let candidates = discoverFiles(sources: sources)
        var nextFiles: [String: CachedFileSummary] = [:]
        nextFiles.reserveCapacity(candidates.count)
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
            let parsed = parseFile(candidate)
            let summary = CachedFileSummary(
                mtime: candidate.mtime,
                size: candidate.size,
                agent: candidate.agent,
                sessionKey: candidate.sessionKey,
                sessionLabel: candidate.sessionLabel,
                latestTokensPerSec: parsed.latestTokensPerSec,
                latestTurnTimestamp: parsed.latestTurnTimestamp,
                hourlyByModel: parsed.hourlyByModel
            )
            nextFiles[path] = summary
            results.append(summary)
            dirty = true
        }

        let changed = dirty || nextFiles.count != cache.files.count
        if changed {
            cache.files = nextFiles
            if let cacheURL = sources.cacheURL {
                cacheLock.lock()
                memoryCache[cacheURL] = cache
                cacheLock.unlock()
            }
            saveCache(cache, to: sources.cacheURL)
        }
        return (results, changed)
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

        var availableSet = Set<AgentKind>()

        var totalBreakdown = TokenBreakdown()
        var agentTotals: [AgentKind: TokenBreakdown] = [:]
        var agentModels: [AgentKind: [String: TokenBreakdown]] = [:]
        var agentSessions: [AgentKind: Set<String>] = [:]
        var agentActiveCounts: [AgentKind: Int] = [:]
        var allSessions = Set<String>()
        var sessionEntries: [SessionTokenSummary] = []
        var activeSessionEntries: [SessionTokenSummary] = []

        // Trend accumulators (hourKey for .today, dayKey for .week/.month/.all)
        var trendTokens: [String: [AgentKind: Int64]] = [:]
        var trendCost: [String: [AgentKind: Double]] = [:]
        var trendTurns: [String: [AgentKind: Int]] = [:]
        var trendTimedOut: [String: [AgentKind: Int64]] = [:]
        var trendDuration: [String: [AgentKind: Double]] = [:]

        // Heatmap accumulators
        var heatmapTokens: [String: Int64] = [:]
        var heatmapCost: [String: Double] = [:]
        var heatmapTurns: [String: Int] = [:]
        var heatmapTimedOut: [String: Int64] = [:]
        var heatmapDuration: [String: Double] = [:]
        var activeDaysInPeriod = Set<String>()

        for file in summaries {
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

            let lastTS = max(file.mtime, file.latestTurnTimestamp ?? 0)
            let lastDate = Date(timeIntervalSince1970: lastTS)
            let isLive = now.timeIntervalSince(lastDate) <= liveWindowSeconds

            var filePeriodBreakdown = TokenBreakdown()
            var fileAllBreakdown = TokenBreakdown()
            var fileModelTotals: [String: Int64] = [:]
            var fileAllModelTotals: [String: Int64] = [:]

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
                    let delta = TokenBreakdown(
                        input: counts.input,
                        output: counts.output,
                        cacheRead: counts.cacheRead,
                        cacheWrite: counts.cacheWrite,
                        requests: counts.requests,
                        sessions: 0,
                        costUSD: cost,
                        cacheSavedUSD: saved,
                        timedOutput: counts.timedOutput,
                        durationSeconds: counts.durationSeconds,
                        peakTokensPerSec: counts.peakTokensPerSec
                    )
                    fileAllBreakdown.add(delta)
                    fileAllModelTotals[model, default: 0] += rowTotal

                    heatmapTokens[dKey, default: 0] += rowTotal
                    heatmapCost[dKey, default: 0] += cost
                    heatmapTurns[dKey, default: 0] += counts.requests
                    heatmapTimedOut[dKey, default: 0] += counts.timedOutput
                    heatmapDuration[dKey, default: 0] += counts.durationSeconds

                    guard inPeriod else { continue }
                    activeDaysInPeriod.insert(dKey)

                    totalBreakdown.add(delta)
                    agentTotals[file.agent, default: TokenBreakdown()].add(delta)
                    agentModels[file.agent, default: [:]][model, default: TokenBreakdown()].add(delta)
                    filePeriodBreakdown.add(delta)
                    fileModelTotals[model, default: 0] += rowTotal

                    let bucketKey = (period == .today) ? hKey : dKey
                    trendTokens[bucketKey, default: [:]][file.agent, default: 0] += rowTotal
                    trendCost[bucketKey, default: [:]][file.agent, default: 0] += cost
                    trendTurns[bucketKey, default: [:]][file.agent, default: 0] += counts.requests
                    trendTimedOut[bucketKey, default: [:]][file.agent, default: 0] += counts.timedOutput
                    trendDuration[bucketKey, default: [:]][file.agent, default: 0] += counts.durationSeconds
                }
            }

            let uniqueSession = "\(file.agent.rawValue):\(file.sessionKey)"

            if isLive && fileAllBreakdown.total > 0 {
                agentActiveCounts[file.agent, default: 0] += 1
                var liveTokens = filePeriodBreakdown.total > 0 ? filePeriodBreakdown : fileAllBreakdown
                liveTokens.sessions = 1
                let liveModel = (fileModelTotals.max { $0.value < $1.value } ?? fileAllModelTotals.max { $0.value < $1.value })?.key ?? "unknown"
                activeSessionEntries.append(SessionTokenSummary(
                    id: uniqueSession,
                    agent: file.agent,
                    label: file.sessionLabel,
                    primaryModel: liveModel,
                    lastActive: lastDate,
                    isActive: true,
                    latestTokensPerSec: file.latestTokensPerSec ?? liveTokens.avgTokensPerSec,
                    tokens: liveTokens
                ))
            }

            if filePeriodBreakdown.total > 0 {
                agentSessions[file.agent, default: []].insert(uniqueSession)
                allSessions.insert(uniqueSession)
                filePeriodBreakdown.sessions = 1
                let primaryModel = fileModelTotals.max { $0.value < $1.value }?.key ?? "unknown"
                sessionEntries.append(SessionTokenSummary(
                    id: uniqueSession,
                    agent: file.agent,
                    label: file.sessionLabel,
                    primaryModel: primaryModel,
                    lastActive: lastDate,
                    isActive: isLive,
                    latestTokensPerSec: file.latestTokensPerSec ?? filePeriodBreakdown.avgTokensPerSec,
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
            return AgentTokenSummary(agent: agent, tokens: breakdown, models: models, activeCount: agentActiveCounts[agent] ?? 0)
        }.sorted { $0.tokens.total > $1.tokens.total }

        let allModels = agents.flatMap(\.models).sorted { $0.tokens.total > $1.tokens.total }
        sessionEntries.sort {
            if $0.isActive != $1.isActive { return $0.isActive }
            return $0.lastActive > $1.lastActive
        }
        activeSessionEntries.sort { $0.lastActive > $1.lastActive }

        func makeSpeedMap(key: String) -> (Double, [AgentKind: Double]) {
            let outMap = trendTimedOut[key] ?? [:]
            let durMap = trendDuration[key] ?? [:]
            var byAgent: [AgentKind: Double] = [:]
            var totOut: Int64 = 0
            var totDur: Double = 0
            for (agent, out) in outMap {
                let d = durMap[agent] ?? 0
                if d > 0 && out > 0 {
                    byAgent[agent] = Double(out) / d
                    totOut += out
                    totDur += d
                }
            }
            let overall = totDur > 0 && totOut > 0 ? Double(totOut) / totDur : 0
            return (overall, byAgent)
        }

        let trendBuckets: [TrendBucket]
        if period == .today {
            let todayKey = dayKey(for: todayStart, calendar: calendar)
            trendBuckets = (0..<24).compactMap { hour -> TrendBucket? in
                guard let date = calendar.date(byAdding: .hour, value: hour, to: todayStart) else { return nil }
                let hKey = String(format: "%@-%02d", todayKey, hour)
                let tMap = trendTokens[hKey] ?? [:]
                let cMap = trendCost[hKey] ?? [:]
                let rMap = trendTurns[hKey] ?? [:]
                let (avgSpeed, sMap) = makeSpeedMap(key: hKey)
                return TrendBucket(
                    key: hKey,
                    label: String(format: "%02d", hour),
                    fullLabel: String(format: "%02d:00 – %02d:59", hour, hour),
                    date: date,
                    tokens: tMap.values.reduce(0, +),
                    costUSD: cMap.values.reduce(0, +),
                    turns: rMap.values.reduce(0, +),
                    avgTokensPerSec: avgSpeed,
                    byAgentTokens: tMap,
                    byAgentCost: cMap,
                    byAgentTurns: rMap,
                    byAgentSpeed: sMap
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
                let (avgSpeed, sMap) = makeSpeedMap(key: dKey)
                return TrendBucket(
                    key: dKey,
                    label: shortDayLabel(date),
                    fullLabel: dKey,
                    date: date,
                    tokens: tMap.values.reduce(0, +),
                    costUSD: cMap.values.reduce(0, +),
                    turns: rMap.values.reduce(0, +),
                    avgTokensPerSec: avgSpeed,
                    byAgentTokens: tMap,
                    byAgentCost: cMap,
                    byAgentTurns: rMap,
                    byAgentSpeed: sMap
                )
            }
        }

        let heatmapDaysCount = 364
        let heatmap: [HeatmapDay] = (0..<heatmapDaysCount).compactMap { offset -> HeatmapDay? in
            guard let date = calendar.date(byAdding: .day, value: -(heatmapDaysCount - 1 - offset), to: todayStart) else { return nil }
            let dKey = dayKey(for: date, calendar: calendar)
            let hOut = heatmapTimedOut[dKey] ?? 0
            let hDur = heatmapDuration[dKey] ?? 0
            let hSpeed = hDur > 0 && hOut > 0 ? Double(hOut) / hDur : 0
            return HeatmapDay(
                dayKey: dKey,
                date: date,
                tokens: heatmapTokens[dKey] ?? 0,
                costUSD: heatmapCost[dKey] ?? 0,
                turns: heatmapTurns[dKey] ?? 0,
                avgTokensPerSec: hSpeed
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
            activeSessions: activeSessionEntries,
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

    // MARK: - Per-Agent Parsers (Tokens + Turn Speed)

    private static func parseFile(_ file: CandidateFile) -> ParsedFile {
        let fallbackHour = hourKey(for: Date(timeIntervalSince1970: file.mtime))
        switch file.agent {
        case .claude: return parseClaudeFile(file.url, fallbackHour: fallbackHour)
        case .codex: return parseCodexFile(file.url, fallbackHour: fallbackHour)
        case .antigravity: return parseAntigravityFile(file.url, fallbackHour: fallbackHour, fileMtime: file.mtime)
        case .gemini: return parseGeminiFile(file.url, fallbackHour: fallbackHour)
        }
    }

    /// Claude Code JSONL: deduplicates streaming chunks by (message.id, requestId) and measures turn speed from preceding user trigger -> final assistant chunk.
    static func parseClaudeFile(_ url: URL, fallbackHour: String) -> ParsedFile {
        struct Entry {
            var hour: String
            var model: String
            var input: Int64
            var output: Int64
            var cacheRead: Int64
            var cacheWrite: Int64
            var triggerTS: Double?
            var endTS: Double?
        }
        var deduped: [String: Entry] = [:]
        var dedupOrder: [String] = []
        var anonymous: [Entry] = []
        var lastTriggerTS: Double?

        let needleUsage = Array("\"usage\"".utf8)
        let needleTokens = Array("input_tokens".utf8)
        let needleUser = Array("\"type\":\"user\"".utf8)
        let needleUserSpaced = Array("\"type\": \"user\"".utf8)

        streamLines(at: url) { lineData in
            if containsBytes(lineData, needle: needleUser) || containsBytes(lineData, needle: needleUserSpaced) {
                if let ts = extractTimestampFast(from: lineData) {
                    lastTriggerTS = ts
                }
                return
            }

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
            let ts = (root["timestamp"] as? String).flatMap(timestampFromISO8601)
            let hour = ts.map { hourKey(for: Date(timeIntervalSince1970: $0)) } ?? fallbackHour

            let msgId = msg["id"] as? String
            let reqId = root["requestId"] as? String
            if let key = makeDedupKey(msgId, reqId) {
                if var prev = deduped[key] {
                    if output >= prev.output {
                        prev.input = input
                        prev.output = output
                        prev.cacheRead = cacheRead
                        prev.cacheWrite = cacheWrite
                        prev.hour = hour
                        prev.model = model
                    }
                    if let ts, ts > (prev.endTS ?? 0) { prev.endTS = ts }
                    deduped[key] = prev
                } else {
                    dedupOrder.append(key)
                    deduped[key] = Entry(
                        hour: hour, model: model,
                        input: input, output: output, cacheRead: cacheRead, cacheWrite: cacheWrite,
                        triggerTS: lastTriggerTS, endTS: ts
                    )
                    lastTriggerTS = nil
                }
            } else {
                anonymous.append(Entry(
                    hour: hour, model: model,
                    input: input, output: output, cacheRead: cacheRead, cacheWrite: cacheWrite,
                    triggerTS: lastTriggerTS, endTS: ts
                ))
                lastTriggerTS = nil
            }
        }

        var out = ParsedFile()
        func commit(_ entry: Entry) {
            var counts = out.hourlyByModel[entry.hour]?[entry.model] ?? CachedCounts()
            counts.add(input: entry.input, output: entry.output, cacheRead: entry.cacheRead, cacheWrite: entry.cacheWrite)
            if let endTS = entry.endTS {
                if endTS > (out.latestTurnTimestamp ?? 0) { out.latestTurnTimestamp = endTS }
                if let startTS = entry.triggerTS,
                   let tps = counts.recordSpeed(output: entry.output, duration: endTS - startTS) {
                    out.latestTokensPerSec = tps
                }
            }
            out.hourlyByModel[entry.hour, default: [:]][entry.model] = counts
        }
        for key in dedupOrder {
            if let entry = deduped[key] { commit(entry) }
        }
        for entry in anonymous { commit(entry) }
        return out
    }

    /// Codex JSONL: tracks `turn_context` model, computes exact deltas from cumulative `total_token_usage`, and measures turn speed between consecutive turn events.
    static func parseCodexFile(_ url: URL, fallbackHour: String) -> ParsedFile {
        var out = ParsedFile()
        var currentModel = "codex"
        var prevInput: Int64 = 0
        var prevCached: Int64 = 0
        var prevCacheWrite: Int64 = 0
        var prevOutput: Int64 = 0
        var hasPrevious = false
        var lastEventTS: Double?

        let needleToken = Array("\"token_count\"".utf8)
        let needleTurn = Array("\"turn_context\"".utf8)
        let needleTaskStart = Array("\"task_started\"".utf8)
        let needleUserMsg = Array("\"user_message\"".utf8)
        let needleFnOut = Array("\"function_call_output\"".utf8)

        streamLines(at: url) { lineData in
            let isToken = containsBytes(lineData, needle: needleToken)
            if !isToken {
                if containsBytes(lineData, needle: needleTurn),
                   let root = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                   root["type"] as? String == "turn_context",
                   let payload = root["payload"] as? [String: Any],
                   let model = payload["model"] as? String, !model.isEmpty {
                    currentModel = normalizeModel(model)
                    if let ts = (root["timestamp"] as? String).flatMap(timestampFromISO8601) {
                        lastEventTS = ts
                    }
                } else if containsBytes(lineData, needle: needleTaskStart)
                            || containsBytes(lineData, needle: needleUserMsg)
                            || containsBytes(lineData, needle: needleFnOut) {
                    if let ts = extractTimestampFast(from: lineData) {
                        lastEventTS = ts
                    }
                }
                return
            }

            guard let root = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                  root["type"] as? String == "event_msg",
                  let payload = root["payload"] as? [String: Any],
                  payload["type"] as? String == "token_count",
                  let info = payload["info"] as? [String: Any] else { return }

            let ts = (root["timestamp"] as? String).flatMap(timestampFromISO8601)
            let hour = ts.map { hourKey(for: Date(timeIntervalSince1970: $0)) } ?? fallbackHour

            var dInput: Int64 = 0
            var dCached: Int64 = 0
            var dCacheWrite: Int64 = 0
            var dOutput: Int64 = 0

            if let total = info["total_token_usage"] as? [String: Any] {
                let curInput = int64(total["input_tokens"])
                let curCached = int64(total["cached_input_tokens"])
                let curCacheWrite = int64(total["cache_write_input_tokens"])
                let curOutput = int64(total["output_tokens"])
                let curSum = curInput + curOutput
                let prevSum = prevInput + prevOutput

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
            } else if let last = info["last_token_usage"] as? [String: Any] {
                dInput = int64(last["input_tokens"])
                dCached = int64(last["cached_input_tokens"])
                dCacheWrite = int64(last["cache_write_input_tokens"])
                dOutput = int64(last["output_tokens"])
            } else {
                return
            }

            let uncachedInput = max(0, dInput - dCached - dCacheWrite)
            guard uncachedInput + dCached + dCacheWrite + dOutput > 0 else { return }

            var counts = out.hourlyByModel[hour]?[currentModel] ?? CachedCounts()
            counts.add(input: uncachedInput, output: dOutput, cacheRead: dCached, cacheWrite: dCacheWrite)
            if let ts {
                if ts > (out.latestTurnTimestamp ?? 0) { out.latestTurnTimestamp = ts }
                if let prevTS = lastEventTS,
                   let tps = counts.recordSpeed(output: dOutput, duration: ts - prevTS) {
                    out.latestTokensPerSec = tps
                }
                lastEventTS = ts
            }
            out.hourlyByModel[hour, default: [:]][currentModel] = counts
        }

        return out
    }

    /// Antigravity transcript.jsonl: `input_tokens`, `cache_read_tokens`, `output_tokens`, deduplicated by `step_index`, measuring turn speed from `PLANNER_RESPONSE` start -> next step start (or file mtime for the latest turn).
    static func parseAntigravityFile(_ url: URL, fallbackHour: String, fileMtime: Double) -> ParsedFile {
        var out = ParsedFile()
        var seenSteps = Set<Int>()
        struct PendingTurn {
            let hour: String
            let model: String
            let output: Int64
            let startTS: Double
        }
        var pending: PendingTurn?

        let needleInput = Array("\"input_tokens\"".utf8)
        let needleOutput = Array("\"output_tokens\"".utf8)
        let needleCreatedAt = Array("\"created_at\"".utf8)
        let needleUserInput = Array("\"USER_INPUT\"".utf8)

        streamLines(at: url) { lineData in
            let hasTokens = containsBytes(lineData, needle: needleInput) || containsBytes(lineData, needle: needleOutput)
            if !hasTokens {
                if let p = pending, containsBytes(lineData, needle: needleCreatedAt),
                   let nextTS = extractTimestampFast(from: lineData, key: "\"created_at\":\"") {
                    let isUser = containsBytes(lineData, needle: needleUserInput)
                    let dt = nextTS - p.startTS
                    // For a non-user follow-up step (tool call / system step), dt is exact generation time;
                    // for a user reply, only accept if short (<= 45s) so user thinking time isn't counted.
                    if !isUser || dt <= 45 {
                        var counts = out.hourlyByModel[p.hour]?[p.model] ?? CachedCounts()
                        if let tps = counts.recordSpeed(output: p.output, duration: dt) {
                            out.latestTokensPerSec = tps
                        }
                        out.hourlyByModel[p.hour, default: [:]][p.model] = counts
                    }
                    pending = nil
                }
                return
            }

            guard let root = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else { return }
            if let step = root["step_index"] as? Int {
                if !seenSteps.insert(step).inserted { return }
            }
            let ts = (root["created_at"] as? String).flatMap(timestampFromISO8601)

            // Close any previous pending turn using this step's start time
            if let p = pending, let ts {
                var counts = out.hourlyByModel[p.hour]?[p.model] ?? CachedCounts()
                if let tps = counts.recordSpeed(output: p.output, duration: ts - p.startTS) {
                    out.latestTokensPerSec = tps
                }
                out.hourlyByModel[p.hour, default: [:]][p.model] = counts
                pending = nil
            }
            let input = int64(root["input_tokens"])
            let cacheRead = int64(root["cache_read_tokens"])
            let cacheWrite = int64(root["cache_write_tokens"])
            let output = int64(root["output_tokens"])
            guard input + cacheRead + cacheWrite + output > 0 else { return }

            let model = normalizeModel(root["model"] as? String ?? "antigravity")
            let hour = ts.map { hourKey(for: Date(timeIntervalSince1970: $0)) } ?? fallbackHour
            out.hourlyByModel[hour, default: [:]][model, default: CachedCounts()].add(
                input: input, output: output, cacheRead: cacheRead, cacheWrite: cacheWrite
            )
            if let ts {
                if ts > (out.latestTurnTimestamp ?? 0) { out.latestTurnTimestamp = ts }
                if output > 0 {
                    pending = PendingTurn(hour: hour, model: model, output: output, startTS: ts)
                }
            }
        }

        // If the final model turn has no subsequent step yet, use file mtime for live speed estimation.
        if let p = pending {
            let dt = fileMtime - p.startTS
            if dt >= 0.5 && dt <= 180 {
                var counts = out.hourlyByModel[p.hour]?[p.model] ?? CachedCounts()
                if let tps = counts.recordSpeed(output: p.output, duration: dt) {
                    out.latestTokensPerSec = tps
                }
                out.hourlyByModel[p.hour, default: [:]][p.model] = counts
            }
        }
        return out
    }

    /// Gemini CLI session-*.json: messages[].tokens { input, output, cached, thoughts, tool, total }.
    static func parseGeminiFile(_ url: URL, fallbackHour: String) -> ParsedFile {
        var out = ParsedFile()
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let messages = root["messages"] as? [[String: Any]] else { return out }

        var prevTS: Double?
        for msg in messages {
            let ts = (msg["timestamp"] as? String).flatMap(timestampFromISO8601)
            defer { if let ts { prevTS = ts } }
            guard let tokens = msg["tokens"] as? [String: Any] else { continue }
            let rawInput = int64(tokens["input"])
            let cached = int64(tokens["cached"])
            let output = int64(tokens["output"]) + int64(tokens["thoughts"])
            let uncachedInput = max(0, rawInput - cached)
            guard uncachedInput + cached + output > 0 else { continue }

            let model = normalizeModel(msg["model"] as? String ?? "gemini")
            let hour = ts.map { hourKey(for: Date(timeIntervalSince1970: $0)) } ?? fallbackHour
            var counts = out.hourlyByModel[hour]?[model] ?? CachedCounts()
            counts.add(input: uncachedInput, output: output, cacheRead: cached, cacheWrite: 0)
            if let ts {
                if ts > (out.latestTurnTimestamp ?? 0) { out.latestTurnTimestamp = ts }
                if let start = prevTS,
                   let tps = counts.recordSpeed(output: output, duration: ts - start) {
                    out.latestTokensPerSec = tps
                }
            }
            out.hourlyByModel[hour, default: [:]][model] = counts
        }
        return out
    }

    // MARK: - Streaming & Fast Byte Helpers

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

    /// Extracts an ISO-8601 timestamp directly from raw JSONL bytes without allocating a JSON object.
    private static func extractTimestampFast(from data: Data, key: String = "\"timestamp\":\"") -> Double? {
        let needle = Array(key.utf8)
        guard data.count >= needle.count + 19 else { return nil }
        return data.withUnsafeBytes { raw -> Double? in
            guard let base = raw.baseAddress else { return nil }
            let hit = needle.withUnsafeBytes { np in
                memmem(base, data.count, np.baseAddress, needle.count)
            }
            guard let hit else { return nil }
            let valueStart = base.distance(to: UnsafeRawPointer(hit)) + needle.count
            guard valueStart >= needle.count, valueStart + 19 <= data.count else { return nil }
            let ptr = base.assumingMemoryBound(to: UInt8.self).advanced(by: valueStart)
            let maxLen = min(35, data.count - valueStart)
            var len = 0
            while len < maxLen && ptr[len] != UInt8(ascii: "\"") { len += 1 }
            guard len >= 19 else { return nil }
            let slice = UnsafeBufferPointer(start: ptr, count: len)
            return timestampFromISO8601Bytes(slice)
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

    /// Fast UTC ISO-8601 parser supporting fractional seconds (e.g. "2026-12-08T17:31:46.123Z").
    static func timestampFromISO8601(_ text: String) -> Double? {
        let bytes = Array(text.utf8)
        return bytes.withUnsafeBufferPointer { timestampFromISO8601Bytes($0) }
    }

    private static func timestampFromISO8601Bytes(_ bytes: UnsafeBufferPointer<UInt8>) -> Double? {
        let count = bytes.count
        guard count >= 19,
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

        var fractional = 0.0
        var tzOffsetSeconds = 0
        var i = 19
        if i < count && bytes[i] == UInt8(ascii: ".") {
            i += 1
            var scale = 0.1
            while i < count && bytes[i] >= UInt8(ascii: "0") && bytes[i] <= UInt8(ascii: "9") {
                fractional += Double(bytes[i] - UInt8(ascii: "0")) * scale
                scale *= 0.1
                i += 1
            }
        }
        if i < count {
            if bytes[i] == UInt8(ascii: "Z") || bytes[i] == UInt8(ascii: "z") {
                tzOffsetSeconds = 0
            } else if bytes[i] == UInt8(ascii: "+") || bytes[i] == UInt8(ascii: "-") {
                let sign = bytes[i] == UInt8(ascii: "+") ? 1 : -1
                if i + 6 <= count, bytes[i + 3] == UInt8(ascii: ":"),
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
        return TimeInterval(timegm(&tmStruct)) + fractional - TimeInterval(tzOffsetSeconds)
    }

    static func hourKeyFromISO8601(_ text: String, calendar: Calendar = .current) -> String? {
        guard let ts = timestampFromISO8601(text) else { return nil }
        return hourKey(for: Date(timeIntervalSince1970: ts), calendar: calendar)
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
              cache.version == 3 else { return DiskCache() }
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
        let cacheURL = appSupport?.appendingPathComponent("MonitorX/agent-tokens-cache-v3.json")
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

        // (agent, label, model, in, out, cacheRead, cacheWrite, baseTokPerSec, activeSecondsAgo)
        let specs: [(AgentKind, String, String, Int64, Int64, Int64, Int64, Double, Double)] = [
            (.antigravity, "MonitorX", "gemini-4-neon-high", 680_000, 92_000, 7_400_000, 0, 68.4, 12),
            (.claude, "api-server", "claude-opus-5-5", 120_000, 84_000, 5_600_000, 420_000, 79.2, 35),
            (.codex, "web-client", "gpt-6.2-sol", 340_000, 48_000, 3_900_000, 0, 42.5, 2400),
            (.gemini, "cli-tools", "gemini-3-flash-preview", 210_000, 34_000, 820_000, 0, 96.0, 5400),
        ]

        for (sIdx, spec) in specs.enumerated() {
            var hourly: [String: [String: AgentTokenScanner.CachedCounts]] = [:]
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
                    let outTok = Int64(Double(spec.4) * scale)
                    let speedJitter = spec.7 * (0.88 + Double((dayOffset + hr) % 5) * 0.06)
                    let counts = AgentTokenScanner.CachedCounts(
                        input: Int64(Double(spec.3) * scale),
                        output: outTok,
                        cacheRead: Int64(Double(spec.5) * scale),
                        cacheWrite: Int64(Double(spec.6) * scale),
                        requests: max(2, Int(8 * scale)),
                        timedOutput: outTok,
                        durationSeconds: Double(outTok) / max(1, speedJitter),
                        peakTokensPerSec: speedJitter * 1.18
                    )
                    hourly[key, default: [:]][spec.2] = counts
                }
            }
            let ts = now.timeIntervalSince1970 - spec.8
            list.append(AgentTokenScanner.CachedFileSummary(
                mtime: ts,
                size: 4096,
                agent: spec.0,
                sessionKey: "demo-\(spec.0.rawValue)",
                sessionLabel: spec.1,
                latestTokensPerSec: spec.7,
                latestTurnTimestamp: ts,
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

    var report = AgentTokenReport(period: .week, filterAgent: nil, total: TokenBreakdown(), agents: [], models: [], sessions: [], activeSessions: [], trend: [], heatmap: [], activeDays: 0, availableAgents: [])
    var todayReport = AgentTokenReport(period: .today, filterAgent: nil, total: TokenBreakdown(), agents: [], models: [], sessions: [], activeSessions: [], trend: [], heatmap: [], activeDays: 0, availableAgents: [])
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
    @ObservationIgnored private var livePolling = false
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
        rescheduleTimer()
        if on { refresh(force: summaries.isEmpty) }
    }

    /// Speeds up incremental refresh to every 3s while the Tokens tab is visible so active sessions update tok/s live.
    func setLivePolling(_ active: Bool) {
        guard livePolling != active else { return }
        livePolling = active
        rescheduleTimer()
        if active { refresh(force: true) }
    }

    private func rescheduleTimer() {
        timer?.invalidate()
        timer = nil
        guard enabled || livePolling else { return }
        let interval: TimeInterval = livePolling ? 3 : 60
        let t = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.refresh(force: false)
        }
        t.tolerance = interval * 0.25
        timer = t
    }

    func shutdown() {
        livePolling = false
        setEnabled(false)
    }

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
        let minCooldown: TimeInterval = livePolling ? 2.5 : 30
        guard force || Date().timeIntervalSince(lastScan) >= minCooldown else { return }
        isScanning = true
        lastScan = Date()
        let period = selectedPeriod
        let filterAgent = selectedAgent
        let hadSummaries = !summaries.isEmpty
        let hadActiveSessions = !report.activeSessions.isEmpty
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let now = Date()
            #if APPSTORE
            let scanned = self?.folderAccess.scanGrantedFolders() ?? []
            let changed = true
            #else
            let scanResult = AgentTokenScanner.scanWithStatus()
            let scanned = scanResult.summaries
            let changed = scanResult.changed
            #endif
            // Skip full re-aggregation when nothing changed on disk and no live sessions could expire.
            let shouldAggregate = force || changed || !hadSummaries || hadActiveSessions
            let nextReport = shouldAggregate
                ? AgentTokenScanner.aggregate(scanned, period: period, filterAgent: filterAgent, now: now)
                : nil
            let nextToday = shouldAggregate
                ? AgentTokenScanner.aggregate(scanned, period: .today, filterAgent: nil, now: now)
                : nil

            DispatchQueue.main.async {
                guard let self else { return }
                #if APPSTORE
                if self.isDemoMode { self.isScanning = false; return }
                #endif
                self.summaries = scanned
                self.isScanning = false
                if shouldAggregate {
                    self.updatedAt = now
                    // Re-aggregate only if user switched period/agent while scan was in flight.
                    if self.selectedPeriod == period && self.selectedAgent == filterAgent,
                       let nextReport, let nextToday {
                        self.report = nextReport
                        self.todayReport = nextToday
                    } else {
                        self.rebuildReport()
                    }
                }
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
