import SwiftUI

struct TokensView: View {
    @Environment(SystemMonitor.self) private var m
    @Environment(\.monitoringWidth) private var width
    @Environment(\.isSnapshot) private var isSnapshot

    private enum DetailTab: String, CaseIterable, Identifiable {
        case agents, models, sessions
        var id: String { rawValue }
        var title: String {
            switch self {
            case .agents: L("Agents")
            case .models: L("Models")
            case .sessions: L("Sessions")
            }
        }
    }

    @State private var detailTab: DetailTab = .agents
    @State private var showRunningOnly = false
    @State private var expandedAgents: Set<AgentKind> = []
    @State private var hoveredTrendKey: String?
    @State private var hoveredHeatmapKey: String?
    @Namespace private var periodNS

    private var monitor: AgentTokenMonitor { m.agentTokens }

    var body: some View {
        let report = monitor.report
        PageScroll {
            VStack(spacing: 14) {
                header(report)
                controls(report)

                #if APPSTORE
                if monitor.isDemoMode && !isSnapshot {
                    demoBanner
                }
                #endif

                if !report.activeSessions.isEmpty {
                    liveRunningCard(report.activeSessions)
                }

                if report.total.total == 0 {
                    emptyState
                } else {
                    kpiGrid(report)
                    visualizationCard(report)
                    compositionCard(report)
                    breakdownCard(report)
                }

                footer
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
            .padding(.bottom, 12)
        }
        .onAppear {
            if !isSnapshot { monitor.setLivePolling(true) }
        }
        .onDisappear {
            if !isSnapshot { monitor.setLivePolling(false) }
        }
    }

    // MARK: - Header & Controls

    private func header(_ report: AgentTokenReport) -> some View {
        let subtitle: String
        if monitor.isScanning && report.total.total == 0 {
            subtitle = L("Collecting…")
        } else if report.total.total > 0 {
            subtitle = L("%1$@ sessions · %2$@ turns", "\(report.total.sessions)", "\(report.total.requests)")
        } else {
            subtitle = L("No token data for this period")
        }
        return PageHeader(title: L("Agent Tokens"), symbol: Tab.tokens.symbol, colors: Tab.tokens.colors, subtitle: subtitle)
    }

    private func controls(_ report: AgentTokenReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                // Period segmented control (sharp labels on top of native Liquid Glass capsule)
                HStack(spacing: 2) {
                    ForEach(TokenPeriod.allCases) { period in
                        let selected = monitor.selectedPeriod == period
                        Button {
                            withAnimation(.spring(duration: 0.30, bounce: 0.20)) {
                                hoveredTrendKey = nil
                                hoveredHeatmapKey = nil
                                monitor.selectedPeriod = period
                            }
                        } label: {
                            Text(period.title)
                                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? Tab.tokens.accent : .secondary)
                                .padding(.horizontal, 10)
                                .frame(height: 24)
                                .background {
                                    if selected {
                                        Capsule()
                                            .fill(Tab.tokens.accent.opacity(0.16))
                                            .overlay {
                                                Capsule().strokeBorder(Tab.tokens.accent.opacity(0.24), lineWidth: 0.7)
                                            }
                                            .matchedGeometryEffect(id: "periodSel", in: periodNS)
                                    }
                                }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(isSnapshot)
                    }
                }
                .padding(3)
                .frame(height: 30)
                .glassSurface(radius: 15, interactive: true)

                Spacer(minLength: 4)

                if !isSnapshot {
                    // Currency toggle ($ / ¥)
                    Button {
                        withAnimation(.snappy(duration: 0.18)) {
                            monitor.currency = monitor.currency == .usd ? .cny : .usd
                        }
                    } label: {
                        Text(monitor.currency == .usd ? "$ USD" : "¥ CNY")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .padding(.horizontal, 11)
                            .frame(height: 30)
                            .glassSurface(radius: 15, interactive: true)
                    }
                    .buttonStyle(.plain)
                    .help(L("Switch currency"))

                    // Refresh button
                    Button { monitor.refresh(force: true) } label: {
                        Group {
                            if monitor.isScanning { ProgressView().controlSize(.mini) }
                            else { Image(systemName: "arrow.clockwise").font(.system(size: 11.5, weight: .semibold)) }
                        }
                        .frame(width: 30, height: 30)
                        .glassSurface(radius: 15, interactive: true)
                    }
                    .buttonStyle(.plain)
                    .disabled(monitor.isScanning)
                    .help(L("Refresh"))
                    .accessibilityLabel(L("Refresh"))

                    #if APPSTORE
                    folderMenu
                    #endif
                }
            }

            // Agent filter pills (when > 1 agent exists or a filter is active)
            if report.availableAgents.count > 1 || monitor.selectedAgent != nil {
                let chipRow = HStack(spacing: 6) {
                    agentChip(agent: nil, label: L("All Agents"))
                    ForEach(report.availableAgents) { agent in
                        agentChip(agent: agent, label: agent.displayName)
                    }
                }
                if isSnapshot {
                    chipRow
                } else {
                    ScrollView(.horizontal, showsIndicators: false) { chipRow }
                        .scrollIndicators(.never)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func agentChip(agent: AgentKind?, label: String) -> some View {
        let selected = monitor.selectedAgent == agent
        let tint = agent?.accent ?? Tab.tokens.accent
        return Button {
            withAnimation(.snappy(duration: 0.2)) {
                hoveredTrendKey = nil
                hoveredHeatmapKey = nil
                monitor.selectedAgent = agent
            }
        } label: {
            HStack(spacing: 5) {
                if let agent {
                    ProviderLogo(provider: agent.logo, size: 12)
                } else {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(selected ? tint : .secondary)
                }
                Text(label)
                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
            }
            .foregroundStyle(selected ? tint : .secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background {
                Capsule().fill(selected ? tint.opacity(0.14) : Color.primary.opacity(0.045))
            }
            .overlay {
                Capsule().strokeBorder(selected ? tint.opacity(0.36) : Color.primary.opacity(0.06), lineWidth: 0.8)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isSnapshot)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            if monitor.isScanning {
                ProgressView().controlSize(.regular)
                Text(L("Collecting…")).font(.caption).foregroundStyle(.secondary)
            } else {
                #if APPSTORE
                if !monitor.hasConnectedFolders && !monitor.isDemoMode {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 26))
                        .foregroundStyle(Tab.tokens.accent)
                    Text(L("Connect local log folders"))
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(L("Select a local log folder for Antigravity, Claude Code, Codex, or Gemini CLI. Only token counts are read locally."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12)
                    if !isSnapshot {
                        HStack(spacing: 8) {
                            Menu {
                                ForEach(AgentKind.allCases) { agent in
                                    Button(agent.displayName) { monitor.connectFolder(for: agent) }
                                }
                            } label: {
                                Label(L("Connect log folder"), systemImage: "folder.badge.plus")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Tab.tokens.accent.opacity(0.22), in: .capsule)
                            }
                            .menuStyle(.button)
                            .buttonStyle(.plain)

                            Button {
                                withAnimation(.snappy) { monitor.setDemoMode(true) }
                            } label: {
                                Text(L("Preview demo data"))
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.primary.opacity(0.08), in: .capsule)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 4)
                    }
                } else {
                    Image(systemName: "sparkles").font(.system(size: 24)).foregroundStyle(.tertiary)
                    Text(L("No token data for this period")).font(.callout).foregroundStyle(.secondary)
                }
                #else
                Image(systemName: "sparkles").font(.system(size: 24)).foregroundStyle(.tertiary)
                Text(L("No token data for this period")).font(.callout).foregroundStyle(.secondary)
                #endif
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 12)
        .glassCard()
    }

    #if APPSTORE
    private var demoBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles.rectangle.stack")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Tab.tokens.accent)
            Text(L("Showing demo data"))
                .font(.caption.weight(.medium))
            Spacer(minLength: 4)
            Menu {
                ForEach(AgentKind.allCases) { agent in
                    Button(agent.displayName) { monitor.connectFolder(for: agent) }
                }
            } label: {
                Text(L("Connect log folder"))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Tab.tokens.accent)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            Button(L("Exit")) {
                withAnimation(.snappy) { monitor.setDemoMode(false) }
            }
            .font(.caption2.weight(.medium))
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .glassSurface(radius: 14, tint: Tab.tokens.accent, tintOpacity: 0.14)
    }

    private var folderMenu: some View {
        Menu {
            Section(L("Connect log folder")) {
                ForEach(AgentKind.allCases) { agent in
                    Button(agent.displayName) { monitor.connectFolder(for: agent) }
                }
            }
            if !monitor.grantedFolders.isEmpty {
                Section(L("Connected folders")) {
                    ForEach(monitor.grantedFolders) { folder in
                        Button(L("Disconnect %1$@ (%2$@)", folder.agent.displayName, folder.displayName)) {
                            monitor.disconnectFolder(folder.id)
                        }
                    }
                    Divider()
                    Button(L("Disconnect all folders"), role: .destructive) {
                        monitor.disconnectAllFolders()
                    }
                }
            }
            Divider()
            Button(monitor.isDemoMode ? L("Exit demo preview") : L("Preview demo data")) {
                withAnimation(.snappy) { monitor.setDemoMode(!monitor.isDemoMode) }
            }
        } label: {
            Image(systemName: "folder.badge.gearshape")
                .font(.system(size: 11.5, weight: .semibold))
                .frame(width: 30, height: 30)
                .glassSurface(radius: 15, interactive: true)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L("Connect log folder"))
        .accessibilityLabel(L("Connect log folder"))
    }
    #endif

    // MARK: - KPI Bento Grid

    private func kpiGrid(_ report: AgentTokenReport) -> some View {
        let cols = width >= 740 ? 4 : 2
        let cur = monitor.currency
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: cols), spacing: 10) {
            kpiCard(
                title: L("Total Tokens"),
                symbol: "sparkles",
                tint: Tab.tokens.accent,
                value: Fmt.tokens(report.total.total),
                caption: L("In %1$@ · Out %2$@", Fmt.tokens(report.total.input), Fmt.tokens(report.total.output))
            )

            kpiCard(
                title: L("Est. Cost"),
                symbol: "dollarsign.circle.fill",
                tint: Theme.down,
                value: cur.format(report.total.costUSD),
                caption: L("Saved %@ via cache", cur.format(report.total.cacheSavedUSD))
            )

            kpiCard(
                title: L("Cache Hit"),
                symbol: "bolt.circle.fill",
                tint: Theme.up,
                value: Fmt.percent(report.total.cacheHitRate, digits: 1),
                caption: L("Cache %@", Fmt.tokens(report.total.cacheTotal)),
                ring: report.total.cacheHitRate
            )

            kpiCard(
                title: L("Reply Speed"),
                symbol: "gauge.with.needle.fill",
                tint: Theme.disk,
                value: Fmt.tokenSpeed(report.total.avgTokensPerSec),
                caption: report.total.peakTokensPerSec > 0
                    ? L("Peak %@", Fmt.tokenSpeed(report.total.peakTokensPerSec))
                    : L("%1$@ turns · %2$@d active", "\(report.total.requests)", "\(report.activeDays)")
            )
        }
    }

    // MARK: - Live Running Sessions Strip

    private func liveRunningCard(_ active: [SessionTokenSummary]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(Theme.down)
                    .frame(width: 7, height: 7)
                    .shadow(color: Theme.down.opacity(0.6), radius: 4)
                Text(L("Running Now"))
                    .font(.system(size: 12.5, weight: .semibold))
                Text("\(active.count)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.down)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Theme.down.opacity(0.16), in: .capsule)
                Spacer()
                Text(L("Live · 3s"))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 6) {
                ForEach(active.prefix(5)) { session in
                    HStack(spacing: 8) {
                        ProviderLogo(provider: session.agent.logo, size: 15)
                        VStack(alignment: .leading, spacing: 1.5) {
                            HStack(spacing: 5) {
                                Text(session.label)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text(session.primaryModel)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.primary.opacity(0.06), in: .capsule)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Text("\(Fmt.tokens(session.tokens.total)) · \(L("%@ turns", "\(session.tokens.requests)"))")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 6)
                        VStack(alignment: .trailing, spacing: 1.5) {
                            Text(Fmt.tokenSpeed(session.latestTokensPerSec ?? session.tokens.avgTokensPerSec))
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.disk)
                                .monospacedDigit()
                            if let avg = session.tokens.avgTokensPerSec {
                                Text(L("Avg %@", Fmt.tokenSpeed(avg)))
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                    }
                    .padding(.vertical, 5)
                    .padding(.horizontal, 8)
                    .background(Color.primary.opacity(0.035), in: .rect(cornerRadius: 10, style: .continuous))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .glassSurface(radius: 18, tint: Theme.down, tintOpacity: 0.08)
    }

    private func kpiCard(title: String, symbol: String, tint: Color, value: String, caption: String, ring: Double? = nil) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 20, height: 20)
                    .background(tint.opacity(0.13), in: Circle())
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 2)
                if let ring {
                    RingGauge(value: ring, colors: [Theme.down2, Theme.up], lineWidth: 3.2)
                        .frame(width: 18, height: 18)
                }
            }
            Text(value)
                .font(.system(size: 23, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(caption)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(radius: 18)
    }

    // MARK: - Trend Chart & GitHub-Style Activity Heatmap

    private func visualizationCard(_ report: AgentTokenReport) -> some View {
        let isHeatmap = report.period == .all
        let metric = monitor.selectedMetric
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(isHeatmap ? L("Activity Heatmap") : (report.period == .today ? L("Hourly Usage") : L("Usage Trend")))
                    .font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 4)
                metricPicker
            }

            if isHeatmap {
                heatmapView(report.heatmap, metric: metric, tint: monitor.selectedAgent?.accent ?? Theme.down)
            } else {
                barTrendView(report.trend, metric: metric, agents: report.agents.map(\.agent))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private var metricPicker: some View {
        HStack(spacing: 2) {
            ForEach(TokenChartMetric.allCases) { metric in
                let selected = monitor.selectedMetric == metric
                Button {
                    withAnimation(.snappy(duration: 0.18)) {
                        monitor.selectedMetric = metric
                    }
                } label: {
                    Text(metric.title)
                        .font(.system(size: 10, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? .primary : .secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background {
                            if selected { Capsule().fill(Color.primary.opacity(0.12)) }
                        }
                }
                .buttonStyle(.plain)
                .disabled(isSnapshot)
            }
        }
        .padding(2)
        .background(Color.primary.opacity(0.05), in: .capsule)
    }

    private func barTrendView(_ buckets: [TrendBucket], metric: TokenChartMetric, agents: [AgentKind]) -> some View {
        let peak = max(0.0001, buckets.map { $0.value(for: metric) }.max() ?? 0)
        let hasValues = buckets.contains { $0.value(for: metric) > 0 }
        let activeBucket = hoveredTrendKey.flatMap { key in buckets.first { $0.key == key } }
        let cur = monitor.currency

        return VStack(alignment: .leading, spacing: 6) {
            // Interactive hover readout or summary peak
            HStack(spacing: 8) {
                if let b = activeBucket {
                    Text(b.fullLabel).font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
                    Text("·").foregroundStyle(.tertiary)
                    if metric == .speed {
                        Text(Fmt.tokenSpeed(b.avgTokensPerSec > 0 ? b.avgTokensPerSec : nil))
                            .font(.system(size: 10.5, weight: .bold)).foregroundStyle(Theme.disk).monospacedDigit()
                        Text(Fmt.tokens(b.tokens)).font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()
                    } else {
                        Text(Fmt.tokens(b.tokens)).font(.system(size: 10.5, weight: .bold)).monospacedDigit()
                        Text(cur.format(b.costUSD)).font(.system(size: 10.5)).foregroundStyle(Theme.down).monospacedDigit()
                        if b.avgTokensPerSec > 0 {
                            Text(Fmt.tokenSpeed(b.avgTokensPerSec)).font(.system(size: 10)).foregroundStyle(Theme.disk).monospacedDigit()
                        }
                    }
                } else {
                    Text(L("Peak: %@", formatMetric(hasValues ? peak : 0, metric: metric)))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer()
            }
            .frame(height: 15)

            // Stacked bar chart with horizontal guide lines
            ZStack(alignment: .bottom) {
                // Subtle grid lines
                VStack(spacing: 0) {
                    Divider().opacity(0.35)
                    Spacer()
                    Divider().opacity(0.25)
                    Spacer()
                    Divider().opacity(0.35)
                }
                .frame(height: 92)

                HStack(alignment: .bottom, spacing: buckets.count > 20 ? 2 : 4) {
                    ForEach(buckets) { bucket in
                        let val = bucket.value(for: metric)
                        let hovered = hoveredTrendKey == bucket.key
                        GeometryReader { geo in
                            let h = val > 0 ? max(4, (geo.size.height - 2) * CGFloat(val / peak)) : 2
                            VStack(spacing: 0) {
                                Spacer(minLength: 0)
                                if val <= 0 {
                                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                                        .fill(Color.primary.opacity(hovered ? 0.20 : 0.07))
                                        .frame(height: 2)
                                } else if metric == .speed {
                                    let c = monitor.selectedAgent?.accent ?? Theme.disk
                                    let alpha = hoveredTrendKey == nil || hovered ? 1.0 : 0.42
                                    RoundedRectangle(cornerRadius: buckets.count > 20 ? 2.5 : 4, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [c.opacity(alpha), c.opacity(alpha * 0.76)],
                                                startPoint: .top, endPoint: .bottom
                                            )
                                        )
                                        .frame(height: h)
                                } else {
                                    let alpha = hoveredTrendKey == nil || hovered ? 1.0 : 0.42
                                    VStack(spacing: 0) {
                                        ForEach(AgentKind.allCases) { agent in
                                            let av = bucket.agentValue(agent, for: metric)
                                            if av > 0 {
                                                Rectangle()
                                                    .fill(
                                                        LinearGradient(
                                                            colors: [agent.accent.opacity(alpha), agent.accent.opacity(alpha * 0.78)],
                                                            startPoint: .top, endPoint: .bottom
                                                        )
                                                    )
                                                    .frame(height: max(1.5, h * CGFloat(av / val)))
                                            }
                                        }
                                    }
                                    .frame(height: h)
                                    .clipShape(.rect(cornerRadius: buckets.count > 20 ? 2.5 : 4, style: .continuous))
                                }
                            }
                            .padding(.vertical, 1)
                            .background {
                                if hovered {
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(Color.primary.opacity(0.08))
                                }
                            }
                        }
                        .contentShape(Rectangle())
                        .onHover { over in
                            guard !isSnapshot else { return }
                            hoveredTrendKey = over ? bucket.key : (hoveredTrendKey == bucket.key ? nil : hoveredTrendKey)
                        }
                    }
                }
                .frame(height: 92)
            }

            // X-axis labels
            if !buckets.isEmpty {
                let step = buckets.count == 24 ? 6 : (buckets.count > 14 ? 7 : 1)
                if step == 1 {
                    HStack(spacing: buckets.count > 20 ? 2 : 4) {
                        ForEach(buckets) { b in
                            Text(b.label)
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                        }
                    }
                } else {
                    HStack {
                        ForEach(Array(buckets.enumerated()), id: \.offset) { idx, b in
                            if idx == 0 || idx == buckets.count - 1 || (idx % step == 0 && idx < buckets.count - 2) {
                                Text(b.label)
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                if idx != buckets.count - 1 { Spacer(minLength: 0) }
                            }
                        }
                    }
                }
            }

            // Agent color legend
            if agents.count > 1 {
                HStack(spacing: 12) {
                    ForEach(agents) { agent in
                        HStack(spacing: 4) {
                            Circle().fill(agent.accent).frame(width: 6, height: 6)
                            Text(agent.displayName).font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
                .padding(.top, 2)
            }
        }
    }

    private func heatmapView(_ days: [HeatmapDay], metric: TokenChartMetric, tint: Color) -> some View {
        // Fit columns cleanly to available card width: ~24 weeks in Quick Panel, up to full 52-week year in Main Window.
        let maxWeeks = min(52, max(20, Int((width - 56) / 14)))
        let visibleCount = min(days.count, maxWeeks * 7)
        let slice = Array(days.suffix(visibleCount))
        let weeks: [[HeatmapDay]] = stride(from: 0, to: slice.count, by: 7).map { i in
            Array(slice[i..<min(i + 7, slice.count)])
        }
        let nonZero = slice.map { $0.value(for: metric) }.filter { $0 > 0 }.sorted()
        let p25 = nonZero.isEmpty ? 1 : nonZero[nonZero.count / 4]
        let p50 = nonZero.isEmpty ? 2 : nonZero[nonZero.count / 2]
        let p75 = nonZero.isEmpty ? 3 : nonZero[(nonZero.count * 3) / 4]

        func level(for v: Double) -> Int {
            if v <= 0 { return 0 }
            if v <= p25 { return 1 }
            if v <= p50 { return 2 }
            if v <= p75 { return 3 }
            return 4
        }

        func cellColor(_ lvl: Int) -> Color {
            switch lvl {
            case 0: Color.primary.opacity(0.06)
            case 1: tint.opacity(0.28)
            case 2: tint.opacity(0.50)
            case 3: tint.opacity(0.75)
            default: tint
            }
        }

        let hoveredDay = hoveredHeatmapKey.flatMap { key in slice.first { $0.dayKey == key } }
        let activeCount = slice.filter { $0.value(for: metric) > 0 }.count
        let cur = monitor.currency

        return VStack(alignment: .leading, spacing: 7) {
            // Hover readout or active-day summary
            HStack(spacing: 8) {
                if let d = hoveredDay {
                    Text(d.dayKey).font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
                    Text("·").foregroundStyle(.tertiary)
                    Text(Fmt.tokens(d.tokens)).font(.system(size: 10.5, weight: .bold)).monospacedDigit()
                    Text(cur.format(d.costUSD)).font(.system(size: 10.5)).foregroundStyle(Theme.down).monospacedDigit()
                    if d.avgTokensPerSec > 0 {
                        Text(Fmt.tokenSpeed(d.avgTokensPerSec)).font(.system(size: 10)).foregroundStyle(Theme.disk).monospacedDigit()
                    }
                } else {
                    Text(L("%1$@ active days in last %2$@ weeks", "\(activeCount)", "\(weeks.count)"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer()
            }
            .frame(height: 15)

            // Heatmap grid
            HStack(alignment: .top, spacing: 3) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                    VStack(spacing: 3) {
                        ForEach(week) { day in
                            let lvl = level(for: day.value(for: metric))
                            let isHovered = hoveredHeatmapKey == day.dayKey
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .fill(cellColor(lvl))
                                .aspectRatio(1, contentMode: .fit)
                                .overlay {
                                    if isHovered {
                                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.85), lineWidth: 1.2)
                                    }
                                }
                                .onHover { over in
                                    guard !isSnapshot else { return }
                                    hoveredHeatmapKey = over ? day.dayKey : (hoveredHeatmapKey == day.dayKey ? nil : hoveredHeatmapKey)
                                }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }

            // Legend row
            HStack(spacing: 6) {
                if let first = slice.first, let last = slice.last {
                    Text("\(shortMonthDay(first.date)) – \(shortMonthDay(last.date))")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(L("Less")).font(.system(size: 9.5)).foregroundStyle(.secondary)
                HStack(spacing: 2.5) {
                    ForEach(0..<5, id: \.self) { lvl in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(cellColor(lvl))
                            .frame(width: 9, height: 9)
                    }
                }
                Text(L("More")).font(.system(size: 9.5)).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Token Composition Card

    private func compositionCard(_ report: AgentTokenReport) -> some View {
        let t = report.total
        let grand = max(1, Double(t.total))
        let cols = width >= 740 ? 4 : 2

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L("Token Breakdown")).font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(L("Cache Hit %@", Fmt.percent(t.cacheHitRate, digits: 1)))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.down)
                    .monospacedDigit()
            }

            StackedBar(segments: [
                .init(value: Double(t.input), color: Theme.cpu),
                .init(value: Double(t.output), color: Theme.mem),
                .init(value: Double(t.cacheRead), color: Theme.down),
                .init(value: Double(t.cacheWrite), color: Theme.disk),
            ], height: 12)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: cols), spacing: 8) {
                compositionTile(color: Theme.cpu, label: L("Input"), count: t.input, share: Double(t.input) / grand)
                compositionTile(color: Theme.mem, label: L("Output"), count: t.output, share: Double(t.output) / grand)
                compositionTile(color: Theme.down, label: L("Cache Read"), count: t.cacheRead, share: Double(t.cacheRead) / grand)
                compositionTile(color: Theme.disk, label: L("Cache Write"), count: t.cacheWrite, share: Double(t.cacheWrite) / grand)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private func compositionTile(color: Color, label: String, count: Int64, share: Double) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color.gradient).frame(width: 7, height: 7)
            Text(label).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 4)
            Text(Fmt.tokens(count)).font(.system(size: 11.5, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(Fmt.percent(share)).font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.04), in: .rect(cornerRadius: 9, style: .continuous))
    }

    // MARK: - Tabbed Detail Breakdown (Agents / Models / Sessions)

    private func breakdownCard(_ report: AgentTokenReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 2) {
                    ForEach(DetailTab.allCases) { tab in
                        let selected = detailTab == tab
                        Button {
                            withAnimation(.snappy(duration: 0.2)) { detailTab = tab }
                        } label: {
                            Text(tab.title)
                                .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? .primary : .secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background {
                                    if selected { Capsule().fill(Color.primary.opacity(0.12)) }
                                }
                        }
                        .buttonStyle(.plain)
                        .disabled(isSnapshot)
                    }
                }
                .padding(2.5)
                .background(Color.primary.opacity(0.05), in: .capsule)

                Spacer()

                if detailTab == .sessions && !isSnapshot {
                    HStack(spacing: 2) {
                        sessionScopeButton(title: L("All"), runningOnly: false)
                        sessionScopeButton(title: L("Running (%@)", "\(report.activeSessions.count)"), runningOnly: true)
                    }
                    .padding(2)
                    .background(Color.primary.opacity(0.05), in: .capsule)
                } else {
                    Text(detailCountLabel(report))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            switch detailTab {
            case .agents:
                VStack(spacing: 8) {
                    ForEach(report.agents) { item in
                        agentDetailRow(item, grandTotal: report.total.total)
                    }
                }
            case .models:
                VStack(spacing: 7) {
                    ForEach(report.models.prefix(15)) { model in
                        modelDetailRow(model, grandTotal: report.total.total)
                    }
                }
            case .sessions:
                let list = showRunningOnly ? report.activeSessions : report.sessions
                if list.isEmpty {
                    Text(showRunningOnly ? L("No active sessions right now") : L("No token data for this period"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 14)
                } else {
                    VStack(spacing: 7) {
                        ForEach(list.prefix(20)) { session in
                            sessionDetailRow(session)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private func sessionScopeButton(title: String, runningOnly: Bool) -> some View {
        let selected = showRunningOnly == runningOnly
        return Button {
            withAnimation(.snappy(duration: 0.18)) { showRunningOnly = runningOnly }
        } label: {
            Text(title)
                .font(.system(size: 10, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? .primary : .secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background {
                    if selected { Capsule().fill(Color.primary.opacity(0.12)) }
                }
        }
        .buttonStyle(.plain)
    }

    private func detailCountLabel(_ report: AgentTokenReport) -> String {
        switch detailTab {
        case .agents: "\(report.agents.count)"
        case .models: "\(report.models.count)"
        case .sessions: "\(report.total.sessions)"
        }
    }

    private func agentDetailRow(_ item: AgentTokenSummary, grandTotal: Int64) -> some View {
        let share = grandTotal > 0 ? Double(item.tokens.total) / Double(grandTotal) : 0
        let expanded = expandedAgents.contains(item.agent)
        let canExpand = !isSnapshot && !item.models.isEmpty
        let cur = monitor.currency

        return VStack(alignment: .leading, spacing: 7) {
            Button {
                guard canExpand else { return }
                withAnimation(.snappy(duration: 0.22)) {
                    if expanded { expandedAgents.remove(item.agent) }
                    else { expandedAgents.insert(item.agent) }
                }
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        ProviderLogo(provider: item.agent.logo, size: 17)
                        Text(item.agent.displayName).font(.system(size: 13, weight: .semibold))
                        if item.activeCount > 0 {
                            HStack(spacing: 3) {
                                Circle().fill(Theme.down).frame(width: 5, height: 5)
                                Text("\(item.activeCount)")
                            }
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Theme.down)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Theme.down.opacity(0.15), in: .capsule)
                        } else {
                            Text(L("%@ sessions", "\(item.tokens.sessions)"))
                                .font(.system(size: 10.5)).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        if let tps = item.tokens.avgTokensPerSec {
                            Text(Fmt.tokenSpeed(tps))
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.disk)
                                .monospacedDigit()
                        }
                        Text(cur.format(item.tokens.costUSD))
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.down)
                            .monospacedDigit()
                        Text(Fmt.tokens(item.tokens.total))
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        if canExpand {
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.07))
                            Capsule().fill(item.agent.accent.gradient)
                                .frame(width: max(3, geo.size.width * CGFloat(share)))
                        }
                    }
                    .frame(height: 4.5)

                    HStack(spacing: 8) {
                        Text(L("In %1$@ · Out %2$@ · Cache %3$@",
                               Fmt.tokens(item.tokens.input),
                               Fmt.tokens(item.tokens.output),
                               Fmt.tokens(item.tokens.cacheTotal)))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 4)
                        Text("\(Fmt.percent(item.tokens.cacheHitRate)) · \(Fmt.percent(share))")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                VStack(alignment: .leading, spacing: 6) {
                    Divider().opacity(0.4)
                    ForEach(item.models.prefix(8)) { model in
                        let modelShare = item.tokens.total > 0 ? Double(model.tokens.total) / Double(item.tokens.total) : 0
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(model.model)
                                    .font(.system(size: 11, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 6)
                                if let tps = model.tokens.avgTokensPerSec {
                                    Text(Fmt.tokenSpeed(tps))
                                        .font(.system(size: 10, weight: .medium, design: .rounded))
                                        .foregroundStyle(Theme.disk)
                                        .monospacedDigit()
                                }
                                Text(cur.format(model.tokens.costUSD))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Theme.down)
                                    .monospacedDigit()
                                Text(Fmt.tokens(model.tokens.total))
                                    .font(.system(size: 11, weight: .semibold))
                                    .monospacedDigit()
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.06))
                                    Capsule().fill(item.agent.accent.opacity(0.75))
                                        .frame(width: max(2, geo.size.width * CGFloat(modelShare)))
                                }
                            }
                            .frame(height: 3.5)
                        }
                    }
                }
                .padding(.leading, 24)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.04), in: .rect(cornerRadius: 13, style: .continuous))
    }

    private func modelDetailRow(_ model: ModelTokenSummary, grandTotal: Int64) -> some View {
        let share = grandTotal > 0 ? Double(model.tokens.total) / Double(grandTotal) : 0
        let cur = monitor.currency
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                ProviderLogo(provider: model.agent.logo, size: 14)
                Text(model.model)
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 6)
                if let tps = model.tokens.avgTokensPerSec {
                    Text(Fmt.tokenSpeed(tps))
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.disk)
                        .monospacedDigit()
                }
                Text(cur.format(model.tokens.costUSD))
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.down)
                    .monospacedDigit()
                Text(Fmt.tokens(model.tokens.total))
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.07))
                    Capsule().fill(model.agent.accent.gradient)
                        .frame(width: max(3, geo.size.width * CGFloat(share)))
                }
            }
            .frame(height: 4)
            HStack {
                Text(L("In %1$@ · Out %2$@ · Cache %3$@",
                       Fmt.tokens(model.tokens.input),
                       Fmt.tokens(model.tokens.output),
                       Fmt.tokens(model.tokens.cacheTotal)))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                if model.tokens.peakTokensPerSec > 0 {
                    Text(L("Peak %@", Fmt.tokenSpeed(model.tokens.peakTokensPerSec)))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else {
                    Text(L("%@ turns", "\(model.tokens.requests)"))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)
        .background(Color.primary.opacity(0.04), in: .rect(cornerRadius: 12, style: .continuous))
    }

    private func sessionDetailRow(_ session: SessionTokenSummary) -> some View {
        let cur = monitor.currency
        let speed = session.isActive ? (session.latestTokensPerSec ?? session.tokens.avgTokensPerSec) : session.tokens.avgTokensPerSec
        return HStack(spacing: 9) {
            ZStack(alignment: .bottomTrailing) {
                ProviderLogo(provider: session.agent.logo, size: 16)
                if session.isActive {
                    Circle()
                        .fill(Theme.down)
                        .frame(width: 6, height: 6)
                        .overlay(Circle().stroke(Color.black.opacity(0.35), lineWidth: 1))
                        .offset(x: 2, y: 2)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(session.label)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if session.isActive {
                        Text(L("LIVE"))
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(Theme.down)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1)
                            .background(Theme.down.opacity(0.16), in: .capsule)
                    }
                    Text(session.primaryModel)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.06), in: .capsule)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                HStack(spacing: 5) {
                    Text(session.isActive ? L("Running Now") : relativeDate(session.lastActive))
                    Text("·")
                    Text(L("%@ turns", "\(session.tokens.requests)"))
                    if let speed {
                        Text("·")
                        Text(Fmt.tokenSpeed(speed)).foregroundStyle(Theme.disk).fontWeight(.medium)
                    }
                }
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                Text(Fmt.tokens(session.tokens.total))
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text(cur.format(session.tokens.costUSD))
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.down)
                    .monospacedDigit()
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)
        .background(
            (session.isActive ? Theme.down.opacity(0.07) : Color.primary.opacity(0.04)),
            in: .rect(cornerRadius: 12, style: .continuous)
        )
    }

    // MARK: - Footer & Formatting

    private var footer: some View {
        HStack {
            if let date = monitor.updatedAt {
                Text(L("Updated: %@", dateString(date)))
            }
            Spacer()
            Text(L("API equivalent estimate"))
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
    }

    private func formatMetric(_ value: Double, metric: TokenChartMetric) -> String {
        switch metric {
        case .tokens: Fmt.tokens(Int64(value.rounded()))
        case .cost: monitor.currency.format(value)
        case .speed: Fmt.tokenSpeed(value > 0 ? value : nil)
        case .turns: L("%@ turns", "\(Int(value.rounded()))")
        }
    }

    private func shortMonthDay(_ date: Date) -> String {
        date.formatted(Date.FormatStyle().month(.abbreviated).day().locale(Localizer.shared.locale))
    }

    private func dateString(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Localizer.shared.locale))
    }

    private func relativeDate(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Localizer.shared.locale
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
