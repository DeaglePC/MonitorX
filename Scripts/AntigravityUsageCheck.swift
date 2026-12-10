import Foundation

@main
struct AntigravityUsageCheck {
    static func main() throws {
        let live = CommandLine.arguments.contains("--live")

        // 1. Parse realistic `agy usage --json` payload (with leading spinner noise & epoch-0 reset_time).
        let sample = """
        \r⠋ Fetching usage...\r{"conversation_id":"","status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","description":"Gemini","buckets":[{"id":"gemini-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0.62,"reset_time":"2026-12-12T23:00:59Z"},{"id":"gemini-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":0.97,"reset_time":"2026-12-09T15:00:33Z"}]},{"name":"Claude and GPT models","buckets":[{"id":"3p-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":1,"reset_time":"1970-01-01T00:00:00Z"},{"id":"3p-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":1,"reset_time":"1970-01-01T00:00:00Z"}]}]}}}
        """
        let snap = try AntigravityUsageReader.parse(Data(sample.utf8))
        precondition(snap.groups.count == 2)
        precondition(snap.groups[0].name == "Gemini Models")
        // Sorted 5h before weekly
        precondition(snap.groups[0].buckets.map(\.window) == ["5h", "weekly"])
        precondition(abs(snap.groups[0].buckets[0].remainingPercent - 97) < 0.01)
        precondition(abs(snap.groups[0].buckets[1].remainingPercent - 62) < 0.01)
        precondition(snap.groups[0].buckets[0].resetsAt != nil)
        // Epoch 0 reset time treated as nil
        precondition(snap.groups[1].buckets[0].resetsAt == nil)
        precondition(snap.groups[1].buckets[1].resetsAt == nil)

        // 2. Reject invalid fraction (> 1) and non-SUCCESS status
        let badFraction = #"{"status":"SUCCESS","command":{"data":{"groups":[{"name":"G","buckets":[{"id":"a","name":"A","window":"5h","remaining_fraction":1.5}]}]}}}"#
        var rejected = false
        do { _ = try AntigravityUsageReader.parse(Data(badFraction.utf8)) } catch { rejected = true }
        precondition(rejected, "Out-of-range remaining_fraction must be rejected")

        let badStatus = #"{"status":"ERROR","command":{"data":{"groups":[]}}}"#
        rejected = false
        do { _ = try AntigravityUsageReader.parse(Data(badStatus.utf8)) } catch { rejected = true }
        precondition(rejected, "Non-SUCCESS status must be rejected")

        // 3. Validate QuotaSnapshotFile.antigravity round-trip
        let encoded = try JSONEncoder().encode(snap)
        let validated = try QuotaSnapshotFile.antigravity(encoded)
        precondition(validated.groups.count == 2)

        // 4. Test subprocess execution with fake CLI script
        #if !APPSTORE
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("agy-check-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fake = dir.appendingPathComponent("agy")
        let script = """
        #!/bin/sh
        printf '%s' '{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"g-5h","name":"5h","window":"5h","remaining_fraction":0.85,"reset_time":"2026-12-09T18:00:00Z"}]}]}}}'
        """
        try script.write(to: fake, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
        let fromCLI = try AntigravityUsageReader.read(executable: fake)
        precondition(fromCLI.groups.count == 1 && abs(fromCLI.groups[0].buckets[0].remainingPercent - 85) < 0.01)

        if live {
            let liveSnap = try AntigravityUsageReader.read()
            print("Live Antigravity quota groups: \(liveSnap.groups.count)")
            for g in liveSnap.groups {
                for b in g.buckets {
                    print("  \(g.name) [\(b.duration)]: \(Int(b.remainingPercent.rounded()))% remaining, resets=\(b.resetsAt.map { Date(timeIntervalSince1970: $0).description } ?? "none")")
                }
            }
        }
        #endif

        print("AntigravityUsageCheck passed.")
    }
}
