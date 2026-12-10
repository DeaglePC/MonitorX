import SwiftUI

struct AntigravityUsageCard: View {
    let usage: AntigravityUsageMonitor
    var displayMode: QuotaDisplayMode = .remaining
    @Environment(\.isSnapshot) private var isSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label { Text(L("Antigravity Usage")) } icon: { ProviderLogo(provider: .antigravity) }
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                if !isSnapshot {
                    Button { usage.refresh() } label: {
                        if usage.isRefreshing { ProgressView().controlSize(.mini) }
                        else { Image(systemName: "arrow.clockwise").foregroundStyle(Color.primary) }
                    }
                    .buttonStyle(.plain)
                    .disabled(usage.isRefreshing)
                    .help(L("Refresh"))
                    .accessibilityLabel(L("Refresh"))
                    #if APPSTORE
                    connectionMenu
                    #endif
                }
            }
            #if APPSTORE
            if !isSnapshot && !usage.isConnected {
                Button(L("Connect quota file")) { usage.connect() }.font(.caption)
                Text(L("Connect a quota snapshot file to view usage.")).font(.caption).foregroundStyle(.secondary)
            }
            #endif
            if usage.errorKey != nil {
                Text(usage.errorMessage)
                    .font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if usage.isStale && usage.updatedAt != nil {
                Text(L("Last reading (may be outdated)")).font(.caption).foregroundStyle(.orange)
            }
            ForEach(Array(usage.groups.enumerated()), id: \.offset) { _, group in
                if usage.groups.count > 1 {
                    Text(group.name).font(.caption.bold())
                }
                ForEach(group.buckets, id: \.id) { bucket in
                    let remaining = bucket.remainingPercent
                    let fillPercent = displayMode.percent(fromRemaining: remaining)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(bucket.duration).foregroundStyle(.secondary)
                            Spacer()
                            Text(displayMode.label(fromRemaining: remaining))
                                .fontWeight(.semibold).monospacedDigit()
                        }
                        .font(.caption)
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.08))
                                Capsule().fill(usage.isStale ? Color.gray : (remaining < 10 ? Color.red : (remaining < 25 ? Color.orange : Theme.down)))
                                    .frame(width: geometry.size.width * fillPercent / 100)
                            }
                        }
                        .frame(height: 5)
                        if let reset = bucket.resetsAt {
                            QuotaResetRow(resetsAt: reset)
                        }
                    }
                }
            }
            if usage.groups.flatMap(\.buckets).isEmpty && usage.errorKey == nil {
                Text(usage.isRefreshing ? L("Collecting…") : L("No quota data available"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let date = usage.updatedAt {
                Text(L("Updated: %@", dateString(date)))
                    .font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    #if APPSTORE
    private var connectionMenu: some View {
        Menu {
            Button(L("Connect quota file")) { usage.connect() }
            if usage.isConnected { Button(L("Disconnect quota file")) { usage.disconnect() } }
        } label: {
            Image(systemName: "ellipsis").foregroundStyle(Color.primary)
                .frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .fixedSize().help(L("Quota settings")).accessibilityLabel(L("Quota settings"))
    }
    #endif

    private func dateString(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Localizer.shared.locale))
    }
}
