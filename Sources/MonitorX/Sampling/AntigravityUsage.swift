import AppKit
import Foundation
import Observation

struct AntigravityQuotaBucket: Codable, Hashable {
    let id: String
    let name: String
    let window: String
    let remainingFraction: Double
    let resetsAt: Double?

    var remainingPercent: Double { max(0, min(100, remainingFraction * 100)) }

    var windowDurationMins: Int? {
        let key = window.lowercased()
        switch key {
        case "5h", "five_hour": return 300
        case "weekly", "7d", "seven_day": return 10080
        case "daily", "24h", "1d": return 1440
        default:
            if key.hasSuffix("h"), let hours = Int(key.dropLast()), hours > 0 { return hours * 60 }
            if key.hasSuffix("d"), let days = Int(key.dropLast()), days > 0 { return days * 1440 }
            return nil
        }
    }

    var duration: String {
        guard let minutes = windowDurationMins else { return name }
        let formatter = DateComponentsFormatter()
        var calendar = Calendar.current
        calendar.locale = Localizer.shared.locale
        formatter.calendar = calendar
        formatter.allowedUnits = [.day, .hour, .minute]
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 2
        return formatter.string(from: TimeInterval(minutes * 60)) ?? name
    }
}

struct AntigravityQuotaGroup: Codable, Hashable {
    let name: String
    let description: String?
    let buckets: [AntigravityQuotaBucket]
}

struct AntigravityQuotaSnapshot: Codable {
    let provider: String
    let updatedAt: Double
    let groups: [AntigravityQuotaGroup]
}

@Observable
final class AntigravityUsageMonitor {
    @ObservationIgnored var onUpdate: (() -> Void)?
    var groups: [AntigravityQuotaGroup] = []
    var updatedAt: Date?
    var isRefreshing = false
    var errorKey: String?
    #if APPSTORE
    @ObservationIgnored private let fileAccess = QuotaFileAccess(provider: "antigravity")
    var isConnected: Bool { fileAccess.isConnected }
    #endif

    var isStale: Bool {
        guard let updatedAt else { return true }
        return errorKey != nil || Date().timeIntervalSince(updatedAt) > 900
            || groups.flatMap(\.buckets).contains { ($0.resetsAt ?? .greatestFiniteMagnitude) <= Date().timeIntervalSince1970 }
    }

    var errorMessage: String {
        switch errorKey {
        case "Couldn't read quota file. Select a valid quota snapshot again.":
            return L("Couldn't read quota file. Select a valid quota snapshot again.")
        case "Antigravity CLI not found":
            return L("Antigravity CLI not found")
        default:
            return L("Couldn't read Antigravity usage. Sign in to Antigravity CLI.")
        }
    }

    /// Most restrictive remaining percentage across all active Antigravity model groups.
    var menuBarRemaining: Double? {
        groups.flatMap(\.buckets).map(\.remainingPercent).min()
    }

    #if APPSTORE
    func connect() {
        guard fileAccess.choose() else { return }
        restartAfterSourceChange()
    }

    func disconnect() {
        fileAccess.disconnect()
        restartAfterSourceChange()
    }

    private func restartAfterSourceChange() {
        let wasEnabled = enabled
        setEnabled(false)
        groups = []; updatedAt = nil; errorKey = nil
        setEnabled(wasEnabled)
        onUpdate?()
    }
    #endif

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var enabled = false
    @ObservationIgnored private var generation = 0

    func setEnabled(_ on: Bool) {
        guard enabled != on else { return }
        enabled = on
        generation += 1
        timer?.invalidate()
        timer = nil
        if on {
            refresh()
            let interval: TimeInterval = Edition.isAppStore ? 5 : 300
            let t = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in self?.refresh() }
            t.tolerance = interval * 0.2
            timer = t
        }
    }

    func shutdown() { setEnabled(false) }

    func refresh() {
        guard enabled, !isRefreshing else { return }
        #if APPSTORE
        guard isConnected else { return }
        #endif
        isRefreshing = true
        let requestGeneration = generation
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Result { () -> AntigravityQuotaSnapshot in
                #if APPSTORE
                guard let self else { throw QuotaSnapshotFile.Invalid.snapshot }
                return try QuotaSnapshotFile.antigravity(self.fileAccess.read())
                #else
                return try AntigravityUsageReader.read()
                #endif
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.isRefreshing = false
                guard self.enabled else { return }
                guard self.generation == requestGeneration else { self.refresh(); return }
                switch result {
                case .success(let snapshot):
                    self.groups = snapshot.groups
                    self.updatedAt = Date(timeIntervalSince1970: snapshot.updatedAt)
                    self.errorKey = nil
                case .failure(let error):
                    #if APPSTORE
                    self.errorKey = "Couldn't read quota file. Select a valid quota snapshot again."
                    #else
                    self.errorKey = error is AntigravityUsageReader.MissingExecutable
                        ? "Antigravity CLI not found"
                        : "Couldn't read Antigravity usage. Sign in to Antigravity CLI."
                    #endif
                }
                self.onUpdate?()
            }
        }
    }
}

/// Read-only quota query via the official `agy usage --json` CLI; credentials stay inside Antigravity.
enum AntigravityUsageReader {
    struct MissingExecutable: Error {}
    struct Unavailable: Error {}
    struct InvalidResponse: Error {}

    static func parse(_ data: Data, now: Date = Date()) throws -> AntigravityQuotaSnapshot {
        guard data.count <= 2 * 1024 * 1024 else { throw InvalidResponse() }
        let jsonData: Data
        if let start = data.firstIndex(of: UInt8(ascii: "{")) {
            jsonData = data[start...]
        } else {
            throw InvalidResponse()
        }
        guard let root = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            throw InvalidResponse()
        }
        if let status = root["status"] as? String, status != "SUCCESS" {
            throw Unavailable()
        }
        guard let command = root["command"] as? [String: Any],
              let payload = command["data"] as? [String: Any],
              let rawGroups = payload["groups"] as? [[String: Any]] else {
            throw InvalidResponse()
        }

        let isoFractional = ISO8601DateFormatter()
        isoFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoBasic = ISO8601DateFormatter()
        isoBasic.formatOptions = [.withInternetDateTime]

        var groups: [AntigravityQuotaGroup] = []
        for rawGroup in rawGroups {
            guard let name = rawGroup["name"] as? String, !name.isEmpty,
                  let rawBuckets = rawGroup["buckets"] as? [[String: Any]] else { continue }
            var buckets: [AntigravityQuotaBucket] = []
            for rawBucket in rawBuckets {
                guard let id = rawBucket["id"] as? String, !id.isEmpty,
                      let bucketName = rawBucket["name"] as? String,
                      let window = rawBucket["window"] as? String,
                      let fractionNumber = rawBucket["remaining_fraction"] as? NSNumber,
                      CFGetTypeID(fractionNumber) != CFBooleanGetTypeID() else { continue }
                let fraction = fractionNumber.doubleValue
                guard fraction.isFinite, (0...1).contains(fraction) else { throw InvalidResponse() }

                var resetsAt: Double? = nil
                if let resetText = rawBucket["reset_time"] as? String, !resetText.isEmpty {
                    let parsed = isoFractional.date(from: resetText) ?? isoBasic.date(from: resetText)
                    if let ts = parsed?.timeIntervalSince1970, ts.isFinite, ts > 86400 {
                        resetsAt = ts
                    }
                }
                buckets.append(AntigravityQuotaBucket(
                    id: id,
                    name: bucketName,
                    window: window,
                    remainingFraction: fraction,
                    resetsAt: resetsAt
                ))
            }
            guard !buckets.isEmpty else { continue }
            buckets.sort { ($0.windowDurationMins ?? Int.max) < ($1.windowDurationMins ?? Int.max) }
            groups.append(AntigravityQuotaGroup(
                name: name,
                description: rawGroup["description"] as? String,
                buckets: buckets
            ))
        }
        guard !groups.isEmpty else { throw InvalidResponse() }
        return AntigravityQuotaSnapshot(provider: "antigravity", updatedAt: now.timeIntervalSince1970, groups: groups)
    }

    static func locateExecutable(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
        #if APPSTORE
        return nil
        #else
        let fm = FileManager.default
        var candidates: [String] = []
        if let explicit = environment["AGY_BIN"], !explicit.isEmpty {
            candidates.append(explicit)
        }
        let home = fm.homeDirectoryForCurrentUser.path
        candidates += [
            home + "/.local/bin/agy",
            "/opt/homebrew/bin/agy",
            "/usr/local/bin/agy"
        ]
        if let pathEnv = environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                let candidate = String(dir) + "/agy"
                if !candidates.contains(candidate) { candidates.append(candidate) }
            }
        }
        return candidates.first(where: fm.isExecutableFile(atPath:)).map { URL(fileURLWithPath: $0) }
        #endif
    }

    static func read(executable: URL? = nil, timeoutInterval: TimeInterval = 25) throws -> AntigravityQuotaSnapshot {
        #if APPSTORE
        throw Unavailable()
        #else
        guard let binary = executable ?? locateExecutable() else {
            throw MissingExecutable()
        }
        let process = Process()
        process.executableURL = binary
        process.arguments = ["usage", "--json"]
        var environment = ProcessInfo.processInfo.environment
        let homeBin = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin").path
        environment["PATH"] = (environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin") + ":\(homeBin):/opt/homebrew/bin:/usr/local/bin"
        process.environment = environment
        process.currentDirectoryURL = FileManager.default.temporaryDirectory

        let output = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        try process.run()
        let timeout = DispatchWorkItem {
            if process.isRunning { process.terminate() }
            DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeoutInterval, execute: timeout)
        defer {
            timeout.cancel()
            if process.isRunning { process.terminate() }
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
            try? output.fileHandleForReading.close()
        }

        var buffer = Data()
        while true {
            let chunk = output.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            buffer.append(chunk)
            guard buffer.count <= 2 * 1024 * 1024 else { throw Unavailable() }
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Unavailable() }
        return try parse(buffer)
        #endif
    }
}
