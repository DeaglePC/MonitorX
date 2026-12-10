import Foundation

enum Fmt {
    static func bytes(_ b: UInt64) -> String { bytes(Double(b)) }

    static func bytes(_ b: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var v = max(0, b), i = 0
        while v >= 1024, i < units.count - 1 { v /= 1024; i += 1 }
        if i == 0 { return "\(Int(v)) B" }
        return String(format: v < 10 ? "%.2f %@" : (v < 100 ? "%.1f %@" : "%.0f %@"), v, units[i])
    }

    static func rate(_ bps: Double) -> String {
        if bps < 1 { return "0 KB/s" }
        if bps < 1024 { return "\(Int(bps)) B/s" }
        return bytes(bps) + "/s"
    }

    /// Ultra-compact for the menu bar: "1.2M", "340K", "0K".
    static func rateCompact(_ bps: Double) -> String {
        let units = ["B", "K", "M", "G"]
        var v = max(0, bps), i = 0
        while v >= 1000, i < units.count - 1 { v /= 1024; i += 1 }
        if i == 0 { return bps < 1 ? "0B" : "\(Int(bps))B" }
        return v < 10 ? String(format: "%.1f%@", v, units[i]) : String(format: "%.0f%@", v, units[i])
    }

    static func percent(_ f: Double, digits: Int = 0) -> String {
        String(format: "%.\(digits)f%%", f * 100)
    }

    static func cpuPercent(_ p: Double) -> String {
        p >= 100 ? String(format: "%.0f%%", p) : String(format: "%.1f%%", p)
    }

    static func uptime(since date: Date) -> String {
        let s = Int(Date().timeIntervalSince(date))
        let d = s / 86400, h = s % 86400 / 3600, m = s % 3600 / 60
        if d > 0 { return L("%1$@ d %2$@ h", "\(d)", "\(h)") }
        if h > 0 { return L("%1$@ h %2$@ min", "\(h)", "\(m)") }
        return L("%@ min", "\(m)")
    }

    static func minutes(_ m: Int) -> String {
        m >= 60 ? L("%1$@ h %2$@ min", "\(m / 60)", "\(m % 60)") : L("%@ min", "\(m)")
    }

    static func temp(_ c: Double) -> String { String(format: "%.0f°C", c) }

    /// Remaining duration until a future reset timestamp ("3 d 11 h", "3 h 45 min", "12 min"), or nil if already passed.
    static func countdown(until date: Date, now: Date = Date()) -> String? {
        let remaining = Int(date.timeIntervalSince(now))
        guard remaining > 0 else { return nil }
        let d = remaining / 86400
        let h = (remaining % 86400) / 3600
        let m = (remaining % 3600) / 60
        if d > 0 { return L("%1$@ d %2$@ h", "\(d)", "\(h)") }
        if h > 0 { return L("%1$@ h %2$@ min", "\(h)", "\(m)") }
        return L("%@ min", "\(max(1, m))")
    }

    /// Formats a reset timestamp with live remaining countdown for tooltips and text snapshots.
    static func resetSummary(_ timestamp: Double, now: Date = Date()) -> String {
        let date = Date(timeIntervalSince1970: timestamp)
        let formatted = date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Localizer.shared.locale))
        if let left = countdown(until: date, now: now) {
            return "\(formatted) (\(L("%@ left", left)))"
        }
        return formatted
    }

    /// Compact human-readable token count: "842", "12.4K", "3.85M", "1.20B".
    static func tokens(_ count: Int64) -> String {
        let value = Double(max(0, count))
        if value < 1_000 { return "\(Int64(value))" }
        let units: [(Double, String)] = [(1_000_000_000, "B"), (1_000_000, "M"), (1_000, "K")]
        for (scale, suffix) in units where value >= scale {
            let scaled = value / scale
            if scaled >= 100 { return String(format: "%.0f%@", scaled, suffix) }
            if scaled >= 10 { return String(format: "%.1f%@", scaled, suffix) }
            return String(format: "%.2f%@", scaled, suffix)
        }
        return "\(Int64(value))"
    }

    /// Output token generation speed: "64.2 tok/s", "142 tok/s", "—".
    static func tokenSpeed(_ tps: Double?) -> String {
        guard let tps, tps.isFinite, tps > 0 else { return "—" }
        if tps >= 100 { return String(format: "%.0f tok/s", tps) }
        if tps >= 10 { return String(format: "%.1f tok/s", tps) }
        return String(format: "%.2f tok/s", tps)
    }
}
