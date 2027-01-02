import Foundation
import Synchronization

/// Only the injected session uses these responses. No global URL handler or network access.
private final class Stub: URLProtocol, @unchecked Sendable {
    struct Reply {
        var status = 200
        var body = Data()
        var headers: [String: String] = [:]
    }
    static let replies = Mutex([String: Reply]())
    static let requests = Mutex([String]())

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        precondition(request.httpMethod == "GET" && request.value(forHTTPHeaderField: "User-Agent") == "MonitorX")
        precondition(request.value(forHTTPHeaderField: "Authorization") == nil && request.value(forHTTPHeaderField: "Cookie") == nil)
        let url = request.url!
        Self.requests.withLock { $0.append(url.lastPathComponent) }
        guard let reply = Self.replies.withLock({ $0[url.lastPathComponent] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        if reply.status == 0 { return } // Simulate a stalled connection until cancellation.
        let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: nil, headerFields: reply.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main
struct ReleaseUpdateCheck {
    static func main() async throws {
        let hash = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        let fixture = """
        {"tag_name":"v1.10.0","draft":false,"prerelease":false,"assets":[
          {"name":"MonitorX-1.10.0.zip","size":12,"state":"uploaded","browser_download_url":"https://example.org"},
          {"name":"MonitorX-1.10.0.dmg","size":3,"state":"uploaded","digest":"sha256:\(hash)",
           "browser_download_url":"https://github.com/DeaglePC/MonitorX/releases/download/v1.10.0/MonitorX-1.10.0.dmg"}
        ]}
        """
        func check(_ current: String, _ json: String = fixture) throws -> ReleaseUpdate? {
            try ReleaseUpdate.available(in: Data(json.utf8), currentVersion: current)
        }
        func reject(_ operation: () throws -> Void) {
            do { try operation(); fatalError("Invalid update accepted") } catch {}
        }

        let release = try check("1.9.9")!
        precondition(release.version == "1.10.0" && release.imageURL.lastPathComponent == "MonitorX-1.10.0.dmg")
        for version in ["1.10.0", "1.10", "1.10.1", "2.0.0-beta.1", "2"] {
            let result = try check(version)
            precondition(result == nil, "Must not downgrade \(version)")
        }
        let beta = try check("1.10.0-beta.1")
        precondition(beta != nil)
        for invalid in ["", "1..2", "1.", "1.2-", "1.2-beta/1", "+1.2", "v1.2", "1/2", "1.2.3.4", String(repeating: "9", count: 80)] {
            precondition(ReleaseVersion(invalid) == nil)
        }
        for (from, to) in [("draft\":false", "draft\":true"), ("prerelease\":false", "prerelease\":true"),
                           ("v1.10.0", "v1.10.0-beta.1"), ("1.10.0", "../1.2"), ("uploaded", "new"),
                           ("github.com", "github.com.fake"), ("https:", "http:"), ("DeaglePC", "Another"),
                           ("/download/v1.10.0/", "/download/v1.9.0/"), (".dmg", ".pkg"),
                           ("size\":3", "size\":0"), ("size\":3", "size\":999999999")] {
            reject { _ = try check("1.0", fixture.replacingOccurrences(of: from, with: to)) }
        }
        let checksums = Data("wrong  MonitorX-1.10.0.dmg.extra\n\(hash)  MonitorX-1.10.0.dmg\n".utf8)
        let digest = try ReleaseUpdate.checksum(for: release.imageURL.lastPathComponent, in: checksums)
        try release.verify(Data("abc".utf8), digest: digest)
        reject { try release.verify(Data("abd".utf8), digest: digest) }
        reject { try release.verify(Data("ab".utf8), digest: digest) }
        reject { _ = try ReleaseUpdate.checksum(for: "another.dmg", in: checksums) }
        reject { _ = try DownloadedUpdate(release: release, data: Data("abc".utf8)) }
        let noDigest = fixture.replacingOccurrences(of: "\"digest\":\"sha256:\(hash)\",", with: "")
        reject { _ = try check("1.0", noDigest) }
        try await networkChecks(noDigest: noDigest, checksums: checksums)

        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let first = root.appendingPathComponent("Current Version.app")
        let second = root.appendingPathComponent("Candidate.app")
        try Data("old".utf8).write(to: first)
        precondition(!DownloadedUpdate.swap(first, second))
        try Data("new".utf8).write(to: second)
        precondition(DownloadedUpdate.swap(first, second))
        precondition(fm.contents(atPath: first.path) == Data("new".utf8))
        precondition(DownloadedUpdate.swap(first, second))
        precondition(fm.contents(atPath: first.path) == Data("old".utf8))
        print("Release checks passed: stable versions, asset selection, integrity, signature rejection and atomic exchange")
        if CommandLine.arguments.contains("--live") { try await live(in: root) }
    }

    static func networkChecks(noDigest: String, checksums: Data) async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Stub.self]
        let client = ReleaseClient(configuration: config)
        do {
            _ = try await client.check(currentVersion: "1.0")
            fatalError("An offline check must not report that the app is current")
        } catch let error as URLError where error.code == .notConnectedToInternet {}
        for status in [403, 429, 404] {
            Stub.replies.withLock { $0["latest"] = .init(status: status, headers: ["X-RateLimit-Remaining": "0"]) }
            do {
                _ = try await client.check(currentVersion: "1.0")
                fatalError("HTTP failure accepted")
            } catch let error as UpdateError {
                precondition(error == (status == 404 ? .invalidRelease : .rateLimited))
            }
        }
        Stub.replies.withLock { $0["latest"] = .init(status: 0) }
        let stalled = Task { try await client.check(currentVersion: "1.0") }
        try await Task.sleep(for: .milliseconds(50))
        stalled.cancel()
        do { _ = try await stalled.value; fatalError("Cancelled check completed") } catch is CancellationError {}

        let releaseJSON = noDigest.replacingOccurrences(of: "MonitorX-1.10.0.zip", with: "SHA256SUMS.txt")
            .replacingOccurrences(of: "https://example.org", with: "https://github.com/DeaglePC/MonitorX/releases/download/v1.10.0/SHA256SUMS.txt")
        Stub.requests.withLock { $0.removeAll() }
        Stub.replies.withLock {
            $0 = ["latest": .init(body: Data(releaseJSON.utf8)), "SHA256SUMS.txt": .init(body: checksums),
                  "MonitorX-1.10.0.dmg": .init(body: Data("oversized".utf8))]
        }
        let release = try await client.check(currentVersion: "1.0")!
        do {
            _ = try await client.download(release) { _ in fatalError("Oversized package reported progress") }
            fatalError("Oversized package accepted")
        } catch UpdateError.verification {}
        precondition(Stub.requests.withLock { $0 } == ["latest", "SHA256SUMS.txt", "MonitorX-1.10.0.dmg"])
        print("Network checks passed: offline, rate limits, HTTP errors, cancellation, checksum fallback and size limit")
    }

    /// Never run downloaded code or touch an installed app. Simulate Launch Services
    /// failing and succeeding with a throwaway, locally created destination.
    static func live(in root: URL) async throws {
        let release = try await ReleaseClient.shared.check(currentVersion: "0.0.1")!
        let progress = Mutex(0.0)
        let download = try await ReleaseClient.shared.download(release) { value in progress.withLock { $0 = value } }
        precondition(progress.withLock { $0 } == 1)
        let app = root.appendingPathComponent("Test MonitorX.app")
        let info = app.appendingPathComponent("Contents/Info.plist")
        try FileManager.default.createDirectory(at: info.deletingLastPathComponent(), withIntermediateDirectories: true)
        let old = try PropertyListSerialization.data(fromPropertyList: [
            "CFBundleIdentifier": "com.monitorx.app", "CFBundleExecutable": "MonitorX", "CFBundleShortVersionString": "0.0.1"
        ], format: .xml, options: 0)
        try old.write(to: info)
        do {
            try await download.install(at: app, currentVersion: "0.0.1") { _ in throw UpdateError.relaunch }
            fatalError("A failed relaunch must roll back")
        } catch UpdateError.relaunch {}
        let restored = try Data(contentsOf: info)
        precondition(restored == old)
        try await download.install(at: app, currentVersion: "0.0.1") { url in precondition(url == app) }
        let updated = try PropertyListSerialization.propertyList(from: Data(contentsOf: info), format: nil) as! [String: Any]
        precondition(updated["CFBundleShortVersionString"] as? String == release.version)
        try Data("corrupt".utf8).write(to: download.imageURL)
        do {
            try await download.install(at: app, currentVersion: "0.0.1") { _ in fatalError("Launched a changed file") }
            fatalError("Changed file accepted")
        } catch UpdateError.verification {}
        download.discard()
        precondition(!FileManager.default.fileExists(atPath: download.imageURL.deletingLastPathComponent().path))
        print("Verified \(release.imageURL.lastPathComponent), progress, signing identity, rollback and replacement in a temporary directory")
    }
}
