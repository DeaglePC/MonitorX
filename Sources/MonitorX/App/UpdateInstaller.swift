#if !APPSTORE
import AppKit
import Security

/// Owns the verified image until the update sheet is dismissed.
final class DownloadedUpdate: Sendable {
    private static let bundleID = "com.monitorx.app"
    // Pin MonitorX's Developer ID even when the running build is locally ad-hoc signed.
    private static let publisher = #"anchor apple generic and certificate leaf[subject.OU] = "A575R22H2C" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"#
    let release: ReleaseUpdate
    let imageURL: URL

    @MainActor private(set) static var isInstalling = false
    static var canReplaceMainApp: Bool {
        Bundle.main.bundleIdentifier == bundleID && Bundle.main.bundleURL.pathExtension == "app"
    }

    init(release: ReleaseUpdate, data: Data) throws {
        self.release = release
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        imageURL = directory.appendingPathComponent(release.imageURL.lastPathComponent)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        do {
            try data.write(to: imageURL)
            try Self.checkSignature(at: imageURL, requirement: Self.publisher)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    deinit { discard() }

    func discard() {
        try? FileManager.default.removeItem(at: imageURL)
        // Only remove the empty directory, never recurse into a lingering mount.
        _ = rmdir(imageURL.deletingLastPathComponent().path)
    }

    private static func checkSignature(at url: URL, requirement: String) throws {
        var code: SecStaticCode?
        var rule: SecRequirement?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(requirement as CFString, [], &rule) == errSecSuccess, let rule,
              SecStaticCodeCheckValidity(code, flags, rule) == errSecSuccess else { throw UpdateError.verification }
    }

    /// Read the plist from disk. Bundle caches can still describe the running version
    /// after a different process has updated the destination.
    private static func info(at app: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard try app.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false,
              let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == bundleID,
              info["CFBundleExecutable"] as? String == "MonitorX" else { throw UpdateError.verification }
        return info
    }

    private func verifyApplication(at app: URL) throws {
        try Self.checkSignature(at: app, requirement: Self.publisher + " and identifier \"\(Self.bundleID)\"")
        let info = try Self.info(at: app)
        guard info["CFBundleShortVersionString"] as? String == release.version else { throw UpdateError.verification }
        if let minimum = info["LSMinimumSystemVersion"] as? String {
            let os = ProcessInfo.processInfo.operatingSystemVersion
            guard let required = ReleaseVersion(minimum),
                  let running = ReleaseVersion("\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"),
                  required <= running else { throw UpdateError.incompatible }
        }
    }

    private static func diskImage(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: timeout)
        defer { timeout.cancel() }
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else { throw UpdateError.installation }
    }

    private func stage(at candidate: URL) throws {
        // Check again after the user has confirmed, before mounting the image.
        try Self.checkSignature(at: imageURL, requirement: Self.publisher)
        let volume = imageURL.deletingLastPathComponent().appendingPathComponent("volume")
        try Self.diskImage(["attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", volume.path, imageURL.path])
        defer {
            do { try Self.diskImage(["detach", volume.path]) }
            catch { try? Self.diskImage(["detach", "-force", volume.path]) }
        }
        try FileManager.default.copyItem(at: volume.appendingPathComponent("MonitorX.app"), to: candidate)
        try verifyApplication(at: candidate)
    }

    @MainActor func installAndRelaunch(currentVersion: String) async throws {
        guard Self.canReplaceMainApp, !Self.isInstalling else { throw UpdateError.installation }
        Self.isInstalling = true
        defer { Self.isInstalling = false }
        try await install(at: Bundle.main.bundleURL, currentVersion: currentVersion, relaunch: Self.relaunch)
        discard()
    }

    @MainActor static func relaunch(_ url: URL) async throws {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        let app = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
        guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier, !app.isTerminated else {
            throw UpdateError.relaunch
        }
    }

    func install(at app: URL, currentVersion: String, relaunch: @MainActor (URL) async throws -> Void) async throws {
        guard app.pathExtension == "app", let current = ReleaseVersion(currentVersion),
              let next = ReleaseVersion(release.version), next > current else { throw UpdateError.installation }
        let fm = FileManager.default
        let directory = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        let candidate = directory.appendingPathComponent("MonitorX.app")
        var removeDirectory = true
        defer { if removeDirectory { try? fm.removeItem(at: directory) } }

        try stage(at: candidate)
        try Task.checkCancellation()
        guard try Self.info(at: app)["CFBundleShortVersionString"] as? String == currentVersion else {
            throw UpdateError.installation
        }

        // Both bundles are on the same volume. One atomic swap keeps the old copy
        // available until Launch Services has accepted a new application instance.
        guard Self.swap(app, candidate) else { throw UpdateError.installation }
        do {
            try await relaunch(app)
        } catch {
            // If rollback itself fails, keep the original bundle for recovery.
            removeDirectory = Self.swap(app, candidate)
            if !removeDirectory { NSLog("MonitorX: previous version retained at %@", candidate.path) }
            throw UpdateError.relaunch
        }
    }

    static func swap(_ first: URL, _ second: URL) -> Bool {
        renamex_np(first.path, second.path, UInt32(RENAME_SWAP)) == 0
    }
}
#endif
