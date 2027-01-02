#if !APPSTORE
import SwiftUI

/// A single sheet on the main window, also used when invoked from the quick panel.
struct UpdateView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var phase: Phase = .checking
    @State private var progress = 0.0
    private let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    private enum Phase {
        case checking, current, available(ReleaseUpdate), downloading(ReleaseUpdate)
        case ready(DownloadedUpdate), installing(DownloadedUpdate), manual(DownloadedUpdate)
        case failed(String)
    }

    private var installing: Bool {
        if case .installing = phase { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center, spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 58, height: 58).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(currentVersion.map { "MonitorX \($0)" } ?? "MonitorX")
                        .font(.subheadline).foregroundStyle(.secondary)
                    status
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !installing {
                HStack(spacing: 10) {
                    Link(destination: notesURL) { Label("GitHub", systemImage: "arrow.up.right.square") }
                    Spacer(minLength: 8)
                    buttons
                }
            }
        }
        .padding(24)
        .frame(width: 430)
        .interactiveDismissDisabled(installing)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            // NSApp exits without necessarily releasing its windows.
            switch phase {
            case .ready(let update), .manual(let update): update.discard()
            default: break
            }
        }
        .environment(\.locale, Localizer.shared.locale)
        .environment(\.layoutDirection, Localizer.shared.layoutDirection)
    }

    private var notesURL: URL {
        switch phase {
        case .available(let release), .downloading(let release): release.notesURL
        case .ready(let update), .manual(let update): update.release.notesURL
        default: ReleaseUpdate.releasesURL
        }
    }

    // Tie each operation to its view's lifetime: closing the sheet cancels network work.
    @ViewBuilder private var status: some View {
        switch phase {
        case .checking:
            Text(L("Checking for updates…"))
            ProgressView().progressViewStyle(.linear).task { await check() }
        case .current:
            Label { Text(L("MonitorX is up to date.")) } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
        case .available(let release):
            Text(L("MonitorX %@ is available.", release.version))
            Text("DMG · " + ByteCountFormatter.string(fromByteCount: release.size, countStyle: .file))
                .font(.caption).foregroundStyle(.secondary)
        case .downloading(let release):
            HStack {
                if progress < 1 {
                    Text(L("Downloading update…"))
                    Spacer()
                    Text(progress, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                } else {
                    Text(L("Verifying update…"))
                }
            }
            ProgressView(value: progress).task { await download(release) }
        case .ready(let update):
            Text(L("MonitorX %@ is ready to install.", update.release.version))
        case .installing(let update):
            Text(L("Installing update…"))
            ProgressView().progressViewStyle(.linear).task { await install(update) }
        case .manual:
            Text(L("Automatic installation failed. Open the disk image to install manually."))
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
        }
    }

    @ViewBuilder private var buttons: some View {
        switch phase {
        case .checking, .downloading:
            Button(L("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
        case .current:
            Button(L("Close")) { dismiss() }.keyboardShortcut(.defaultAction)
        case .available(let release):
            close
            Button(L("Download Update")) { progress = 0; phase = .downloading(release) }.keyboardShortcut(.defaultAction)
        case .ready(let update):
            close
            if currentVersion != nil, DownloadedUpdate.canReplaceMainApp {
                Button(L("Install and Relaunch")) { phase = .installing(update) }.keyboardShortcut(.defaultAction)
            } else {
                openImage(update)
            }
        case .manual(let update):
            close
            openImage(update)
        case .failed:
            close
            Button(L("Try Again")) { phase = .checking }.keyboardShortcut(.defaultAction)
        case .installing:
            EmptyView()
        }
    }

    private var close: some View {
        Button(L("Close")) { dismiss() }.keyboardShortcut(.cancelAction)
    }

    private func openImage(_ update: DownloadedUpdate) -> some View {
        Button(L("Open Disk Image")) {
            if !NSWorkspace.shared.open(update.imageURL) {
                NSWorkspace.shared.activateFileViewerSelecting([update.imageURL])
            }
        }.keyboardShortcut(.defaultAction)
    }

    private func check() async {
        do {
            let release = try await ReleaseClient.shared.check(currentVersion: currentVersion)
            phase = release.map(Phase.available) ?? .current
        } catch {
            fail(error, fallback: L("Couldn't check for updates."))
        }
    }

    private func download(_ release: ReleaseUpdate) async {
        do {
            let update = try await ReleaseClient.shared.download(release) { progress = $0 }
            try Task.checkCancellation()
            phase = .ready(update)
        } catch {
            fail(error, fallback: L("Couldn't download the update."))
        }
    }

    private func fail(_ error: Error, fallback: String) {
        guard !Task.isCancelled else { return }
        switch error {
        case UpdateError.rateLimited: phase = .failed(L("GitHub request limit reached. Try again later."))
        case UpdateError.verification: phase = .failed(L("Update verification failed."))
        default: phase = .failed(fallback)
        }
    }

    private func install(_ update: DownloadedUpdate) async {
        guard let currentVersion else { phase = .manual(update); return }
        do {
            try await update.installAndRelaunch(currentVersion: currentVersion)
            NSApp.terminate(nil)
        } catch UpdateError.verification {
            phase = .failed(L("Update verification failed."))
        } catch UpdateError.incompatible {
            phase = .failed(L("This update requires a newer version of macOS."))
        } catch {
            phase = .manual(update)
        }
    }
}
#endif
