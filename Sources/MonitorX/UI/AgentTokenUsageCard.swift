import SwiftUI

extension AgentKind {
    var logo: ProviderLogo.Provider {
        switch self {
        case .antigravity: .antigravity
        case .claude: .claude
        case .codex: .codex
        case .gemini: .gemini
        }
    }

    var accent: Color {
        switch self {
        case .antigravity: Theme.adaptive(light: (0.16, 0.44, 0.90), dark: (0.30, 0.58, 1.00))
        case .claude: Theme.adaptive(light: (0.80, 0.38, 0.24), dark: (0.90, 0.50, 0.36))
        case .codex: Theme.adaptive(light: (0.07, 0.62, 0.40), dark: (0.18, 0.82, 0.58))
        case .gemini: Theme.adaptive(light: (0.48, 0.34, 0.88), dark: (0.62, 0.48, 1.00))
        }
    }
}

/// Compact summary card on Overview; taps through to the full `Tokens` tab.
struct AgentTokenUsageCard: View {
    let monitor: AgentTokenMonitor
    var onTap: (() -> Void)?
    @Environment(\.isSnapshot) private var isSnapshot

    var body: some View {
        let today = monitor.todayReport
        let fallback = monitor.report
        let active = today.total.total > 0 ? today : fallback
        let cur = monitor.currency

        Button { onTap?() } label: {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    Image(systemName: Tab.tokens.symbol).foregroundStyle(Tab.tokens.accent)
                    Text(L("Agent Tokens")).foregroundStyle(.secondary)
                    Text("·").foregroundStyle(.tertiary)
                    Text(active.period.title).foregroundStyle(.secondary)
                    Spacer()
                    if active.total.total > 0 {
                        Text(cur.format(active.total.costUSD))
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.down)
                            .monospacedDigit()
                    }
                    if !isSnapshot {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .font(.system(size: 12, weight: .semibold))

                if active.total.total == 0 {
                    #if APPSTORE
                    Text(monitor.isScanning ? L("Collecting…") : (monitor.hasConnectedFolders ? L("No token data for this period") : L("Connect local log folders")))
                        .font(.caption).foregroundStyle(.secondary)
                    #else
                    Text(monitor.isScanning ? L("Collecting…") : L("No token data for this period"))
                        .font(.caption).foregroundStyle(.secondary)
                    #endif
                } else {
                    HStack(alignment: .lastTextBaseline, spacing: 8) {
                        Text(Fmt.tokens(active.total.total))
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        if let tps = active.total.avgTokensPerSec {
                            Text(Fmt.tokenSpeed(tps))
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.disk)
                                .monospacedDigit()
                        } else {
                            Text(L("Cache Hit %@", Fmt.percent(active.total.cacheHitRate, digits: 0)))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Theme.up)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 4)
                        HStack(spacing: 8) {
                            ForEach(active.agents.prefix(3)) { item in
                                HStack(spacing: 4) {
                                    ProviderLogo(provider: item.agent.logo, size: 13)
                                    Text(Fmt.tokens(item.tokens.total))
                                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                }
                            }
                        }
                    }

                    StackedBar(segments: active.agents.map {
                        StackedBar.Segment(value: Double($0.tokens.total), color: $0.agent.accent)
                    }, height: 6)
                }
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(radius: 22, tint: Tab.tokens.accent, tintOpacity: 0.10, interactive: true)
        }
        .buttonStyle(.plain)
    }
}
