import Foundation

@main
struct AgentTokensCheck {
    static func main() throws {
        let live = CommandLine.arguments.contains("--live")
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("monitorx-tokens-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = ISO8601DateFormatter().date(from: "2026-12-09T12:00:00Z")!

        // 1. Claude fixture with user trigger + duplicate streaming (msg.id, reqId) lines (120 out / 3.0s = 40 tok/s)
        let claudeDir = root.appendingPathComponent("claude/proj")
        try fm.createDirectory(at: claudeDir, withIntermediateDirectories: true)
        let claudeFile = claudeDir.appendingPathComponent("sess1.jsonl")
        let claudeLines = [
            #"{"type":"user","timestamp":"2026-12-09T09:59:58.000Z","message":{"role":"user","content":"hi"}}"#,
            #"{"type":"assistant","timestamp":"2026-12-09T10:00:00.000Z","requestId":"req_1","message":{"id":"msg_1","model":"claude-opus-5-5","usage":{"input_tokens":10,"output_tokens":50,"cache_read_input_tokens":1000,"cache_creation_input_tokens":200}}}"#,
            #"{"type":"assistant","timestamp":"2026-12-09T10:00:01.000Z","requestId":"req_1","message":{"id":"msg_1","model":"claude-opus-5-5","usage":{"input_tokens":10,"output_tokens":120,"cache_read_input_tokens":1000,"cache_creation_input_tokens":200}}}"#,
            #"{"type":"user","timestamp":"2026-12-01T09:59:55.000Z","message":{"role":"user","content":"old"}}"#,
            #"{"type":"assistant","timestamp":"2026-12-01T10:00:00.000Z","requestId":"req_2","message":{"id":"msg_2","model":"claude-sonnet-5-5","usage":{"input_tokens":500,"output_tokens":300,"cache_read_input_tokens":0,"cache_creation_input_tokens":0}}}"#
        ].joined(separator: "\n") + "\n"
        try claudeLines.write(to: claudeFile, atomically: true, encoding: .utf8)

        // 2. Codex fixture with cumulative total_token_usage + duplicate event + nested cached_input_tokens
        let codexDir = root.appendingPathComponent("codex/2026/12/09")
        try fm.createDirectory(at: codexDir, withIntermediateDirectories: true)
        let codexFile = codexDir.appendingPathComponent("rollout-1.jsonl")
        let codexLines = [
            #"{"timestamp":"2026-12-09T09:00:00Z","type":"turn_context","payload":{"model":"gpt-6.2-sol"}}"#,
            #"{"timestamp":"2026-12-09T09:00:10Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1000,"cached_input_tokens":400,"output_tokens":100,"total_tokens":1100},"last_token_usage":{"input_tokens":1000,"cached_input_tokens":400,"output_tokens":100,"total_tokens":1100}}}}"#,
            // Duplicate event with identical total_token_usage must be skipped
            #"{"timestamp":"2026-12-09T09:00:11Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1000,"cached_input_tokens":400,"output_tokens":100,"total_tokens":1100},"last_token_usage":{"input_tokens":1000,"cached_input_tokens":400,"output_tokens":100,"total_tokens":1100}}}}"#,
            // Next turn: +2000 input (+1500 cached), +250 output
            #"{"timestamp":"2026-12-09T09:01:00Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":3000,"cached_input_tokens":1900,"output_tokens":350,"total_tokens":3350},"last_token_usage":{"input_tokens":2000,"cached_input_tokens":1500,"output_tokens":250,"total_tokens":2250}}}}"#
        ].joined(separator: "\n") + "\n"
        try codexLines.write(to: codexFile, atomically: true, encoding: .utf8)

        // 3. Antigravity fixture with duplicate step_index, separate cache_read_tokens, and follow-up step for 300/6s = 50 tok/s
        let agyLogDir = root.appendingPathComponent("agy/conv-1/.system_generated/logs")
        try fm.createDirectory(at: agyLogDir, withIntermediateDirectories: true)
        let agyFile = agyLogDir.appendingPathComponent("transcript.jsonl")
        let agyLines = [
            #"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","created_at":"2026-12-09T08:00:00Z","model":"gemini-4-neon-high","input_tokens":2000,"cache_read_tokens":5000,"output_tokens":300}"#,
            #"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","created_at":"2026-12-09T08:00:00Z","model":"gemini-4-neon-high","input_tokens":2000,"cache_read_tokens":5000,"output_tokens":300}"#,
            #"{"step_index":2,"source":"MODEL","type":"GENERIC","created_at":"2026-12-09T08:00:06Z"}"#
        ].joined(separator: "\n") + "\n"
        try agyLines.write(to: agyFile, atomically: true, encoding: .utf8)

        // 4. Gemini CLI fixture (user -> gemini 4.0s -> 200 out / 4s = 50 tok/s)
        let geminiDir = root.appendingPathComponent("gemini/proj/chats")
        try fm.createDirectory(at: geminiDir, withIntermediateDirectories: true)
        let geminiFile = geminiDir.appendingPathComponent("session-2026-12-09.json")
        let geminiJSON = #"{"messages":[{"type":"user","timestamp":"2026-12-09T06:59:56.000Z"},{"type":"gemini","timestamp":"2026-12-09T07:00:00.000Z","model":"gemini-3-flash-preview","tokens":{"input":1000,"cached":200,"output":50,"thoughts":150,"total":1200}}]}"#
        try geminiJSON.write(to: geminiFile, atomically: true, encoding: .utf8)

        let cacheURL = root.appendingPathComponent("cache.json")
        let sources = AgentTokenScanner.Sources(
            claudeRoots: [root.appendingPathComponent("claude")],
            codexRoots: [root.appendingPathComponent("codex")],
            antigravityRoots: [root.appendingPathComponent("agy")],
            geminiRoots: [root.appendingPathComponent("gemini")],
            cacheURL: cacheURL
        )

        let scanned = AgentTokenScanner.scan(sources: sources)
        precondition(fm.fileExists(atPath: cacheURL.path), "Disk cache must be created")

        let allReport = AgentTokenScanner.aggregate(scanned, period: .all, now: now, calendar: cal)
        let byAgent = Dictionary(uniqueKeysWithValues: allReport.agents.map { ($0.agent, $0) })

        // Claude: msg_1 (10 + 120 + 1000 + 200 = 1330, 120/3s = 40 tok/s) + msg_2 (500 + 300 = 800, 300/5s = 60 tok/s) = 2130
        precondition(byAgent[.claude]?.tokens.total == 2130, "Claude total mismatch: \(String(describing: byAgent[.claude]?.tokens))")
        precondition(byAgent[.claude]?.tokens.output == 420)
        precondition(abs((byAgent[.claude]?.tokens.avgTokensPerSec ?? 0) - 52.5) < 0.2, "Claude speed mismatch: \(String(describing: byAgent[.claude]?.tokens.avgTokensPerSec))")
        // Codex: input=1100 (3000 - 1900), cacheRead=1900, output=350 -> total=3350, speed: 100/10s + 250/50s = 350/60s
        precondition(byAgent[.codex]?.tokens.total == 3350, "Codex total mismatch: \(String(describing: byAgent[.codex]?.tokens))")
        precondition(byAgent[.codex]?.tokens.input == 1100 && byAgent[.codex]?.tokens.cacheRead == 1900)
        precondition((byAgent[.codex]?.tokens.avgTokensPerSec ?? 0) > 5.0, "Codex speed mismatch")
        // Antigravity: 2000 + 5000 + 300 = 7300 (300/6s = 50 tok/s)
        precondition(byAgent[.antigravity]?.tokens.total == 7300)
        precondition(abs((byAgent[.antigravity]?.tokens.avgTokensPerSec ?? 0) - 50.0) < 0.2, "Antigravity speed mismatch")
        // Gemini: (1000 - 200) + 200 + (50 + 150) = 1200 (200/4s = 50 tok/s)
        precondition(byAgent[.gemini]?.tokens.total == 1200)
        precondition(abs((byAgent[.gemini]?.tokens.avgTokensPerSec ?? 0) - 50.0) < 0.2, "Gemini speed mismatch")

        // Period filtering: 7D excludes 2026-12-01 (msg_2 = 800)
        let weekReport = AgentTokenScanner.aggregate(scanned, period: .week, now: now, calendar: cal)
        let weekClaude = weekReport.agents.first { $0.agent == .claude }
        precondition(weekClaude?.tokens.total == 1330, "7D period filter mismatch: \(String(describing: weekClaude?.tokens.total))")
        precondition(weekReport.total.costUSD > 0 && weekReport.total.cacheSavedUSD > 0, "Cost & cache savings must be calculated")
        precondition(weekReport.total.cacheHitRate > 0.5, "Cache hit rate should reflect cached reads")

        // Hourly breakdown for .today
        let todayReport = AgentTokenScanner.aggregate(scanned, period: .today, now: now, calendar: cal)
        precondition(todayReport.trend.count == 24, "Today trend must have 24 hourly buckets")
        precondition(todayReport.trend.map(\.tokens).reduce(0, +) == todayReport.total.total)

        // Single-agent filter
        let codexOnly = AgentTokenScanner.aggregate(scanned, period: .week, filterAgent: .codex, now: now, calendar: cal)
        precondition(codexOnly.agents.count == 1 && codexOnly.agents[0].agent == .codex)
        precondition(codexOnly.total.total == 3350)
        precondition(codexOnly.availableAgents.count == 4)

        // Heatmap generation
        precondition(allReport.heatmap.count == 364)
        precondition(allReport.heatmap.contains { $0.dayKey == "2026-12-09" && $0.tokens > 0 })

        // Warm cache re-scan returns identical result
        let cachedScan = AgentTokenScanner.scan(sources: sources)
        let cachedReport = AgentTokenScanner.aggregate(cachedScan, period: .all, now: now, calendar: cal)
        precondition(cachedReport.total.total == allReport.total.total)

        print("AgentTokensCheck fixture tests passed!")

        if live {
            let t0 = Date()
            let liveSummaries = AgentTokenScanner.scan()
            let dt1 = Date().timeIntervalSince(t0)
            let t1 = Date()
            _ = AgentTokenScanner.scan()
            let dt2 = Date().timeIntervalSince(t1)
            print(String(format: "Live scan (%d files): cold/initial=%.2fs, cached=%.3fs", liveSummaries.count, dt1, dt2))
            for period in [TokenPeriod.today, .week, .month, .all] {
                let rep = AgentTokenScanner.aggregate(liveSummaries, period: period)
                print("  [\(period.rawValue)] Total: \(Fmt.tokens(rep.total.total)) | Speed: \(Fmt.tokenSpeed(rep.total.avgTokensPerSec)) (peak \(Fmt.tokenSpeed(rep.total.peakTokensPerSec))) | Active: \(rep.activeSessions.count) | \(rep.total.sessions) sessions")
                for a in rep.agents {
                    print("    - \(a.agent.displayName): \(Fmt.tokens(a.tokens.total)) (\(Fmt.tokenSpeed(a.tokens.avgTokensPerSec)), peak=\(Fmt.tokenSpeed(a.tokens.peakTokensPerSec)), active=\(a.activeCount), sessions=\(a.tokens.sessions))")
                }
            }
        }
    }
}
