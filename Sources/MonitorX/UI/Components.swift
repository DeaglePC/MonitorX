import SwiftUI
import AppKit

// MARK: - Theme

enum Theme {
    /// Returns a deeper, higher-contrast color in Light Mode and a vibrant luminous tone in Dark Mode.
    static func adaptive(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = isDark ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }

    static let cpu = adaptive(light: (0.15, 0.44, 0.94), dark: (0.28, 0.56, 1.00))
    static let cpu2 = adaptive(light: (0.08, 0.60, 0.84), dark: (0.35, 0.85, 1.00))
    static let mem = adaptive(light: (0.54, 0.28, 0.90), dark: (0.70, 0.40, 1.00))
    static let mem2 = adaptive(light: (0.85, 0.25, 0.56), dark: (1.00, 0.44, 0.74))
    static let down = adaptive(light: (0.06, 0.62, 0.36), dark: (0.18, 0.84, 0.54))
    static let down2 = adaptive(light: (0.14, 0.74, 0.48), dark: (0.45, 0.95, 0.75))
    static let up = adaptive(light: (0.05, 0.52, 0.85), dark: (0.24, 0.77, 1.00))
    static let disk = adaptive(light: (0.84, 0.40, 0.04), dark: (1.00, 0.60, 0.20))
    static let disk2 = adaptive(light: (0.78, 0.52, 0.04), dark: (1.00, 0.82, 0.26))
    static let temp = adaptive(light: (0.86, 0.20, 0.26), dark: (0.98, 0.34, 0.40))
    static let temp2 = adaptive(light: (0.90, 0.40, 0.24), dark: (1.00, 0.58, 0.42))
    static let hw = adaptive(light: (0.32, 0.36, 0.88), dark: (0.48, 0.52, 1.00))
    static let hw2 = adaptive(light: (0.48, 0.44, 0.92), dark: (0.66, 0.62, 1.00))
    static let tokens = adaptive(light: (0.29, 0.36, 0.90), dark: (0.44, 0.54, 1.00))
    static let tokens2 = adaptive(light: (0.48, 0.34, 0.92), dark: (0.62, 0.46, 1.00))

    /// Bars stay calm until a process gets heavy, then warm up so hot spots pop out.
    static func heat(_ severity: Double, base: Color) -> Color {
        switch severity {
        case ..<0.35: return base
        case ..<0.65: return .yellow
        case ..<1.0: return .orange
        default: return Color(red: 1, green: 0.27, blue: 0.23)
        }
    }

    static func severity(_ metric: ProcMetric, value: Double, totalMem: UInt64) -> Double {
        switch metric {
        case .cpu: return value / 100
        case .memory: return value / (Double(max(totalMem, 1)) * 0.20)
        case .network: return value / (10 * 1024 * 1024)
        case .disk: return value / (50 * 1024 * 1024)
        }
    }
}

enum Tab: String, CaseIterable, Identifiable {
    case overview, tokens, cpu, memory, network, disk, sensors, hardware
    var id: String { rawValue }

    /// Tabs offered by this edition (the sandboxed App Store build has no sensor or local agent-token pages).
    static var available: [Tab] {
        allCases.filter {
            ($0 != .sensors || Edition.hasSensors) && ($0 != .tokens || Edition.hasAgentTokens)
        }
    }

    var title: String {
        switch self {
        case .overview: L("Overview")
        case .tokens: L("Tokens")
        case .cpu: L("CPU")
        case .memory: L("Memory")
        case .network: L("Network")
        case .disk: L("Disk")
        case .sensors: L("Sensors")
        case .hardware: L("Hardware")
        }
    }

    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2.fill"
        case .tokens: "sparkles"
        case .cpu: "cpu.fill"
        case .memory: "memorychip.fill"
        case .network: "arrow.up.arrow.down.circle.fill"
        case .disk: "internaldrive.fill"
        case .sensors: "thermometer.medium"
        case .hardware: "laptopcomputer"
        }
    }

    var colors: [Color] {
        switch self {
        case .overview: [Theme.hw2, Theme.cpu]
        case .tokens: [Theme.tokens2, Theme.tokens]
        case .cpu: [Theme.cpu2, Theme.cpu]
        case .memory: [Theme.mem2, Theme.mem]
        case .network: [Theme.down2, Theme.down]
        case .disk: [Theme.disk2, Theme.disk]
        case .sensors: [Theme.temp2, Theme.temp]
        case .hardware: [Theme.hw2, Theme.hw]
        }
    }

    var accent: Color { colors[1] }
}

// MARK: - Snapshot mode

/// True while a page is being rendered into a share image (see `Snapshot`). Pages then lay out at full
/// height, Liquid Glass is replaced by flat surfaces (glass can't be captured offscreen) and interactive
/// controls are dropped.
private struct SnapshotKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var isSnapshot: Bool {
        get { self[SnapshotKey.self] }
        set { self[SnapshotKey.self] = newValue }
    }
}

/// Horizontal room the page headers leave for the share and settings buttons.
let headerTrailingRoom: CGFloat = 84

private struct MonitoringWidthKey: EnvironmentKey { static let defaultValue: CGFloat = 420 }
extension EnvironmentValues {
    var monitoringWidth: CGFloat {
        get { self[MonitoringWidthKey.self] }
        set { self[MonitoringWidthKey.self] = newValue }
    }
}

/// A page's scroll container; in snapshot mode the content is laid out at its full height instead.
/// Uses `.scrollIndicators(.never)` to avoid macOS legacy 17pt scrollbar gutters when a mouse is connected,
/// paired with a refined auto-fading floating pill indicator that supports hover-expand and drag-to-scroll.
struct PageScroll<Content: View>: View {
    @Environment(\.isSnapshot) private var isSnapshot
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder var content: Content

    @State private var scrollPosition = ScrollPosition(edge: .top)
    @State private var metrics = ScrollMetrics()
    @State private var hasMeasured = false
    @State private var isVisible = false
    @State private var isHovering = false
    @State private var isDragging = false
    @State private var dragGrabOffset: CGFloat?
    @State private var hideTask: Task<Void, Never>?

    private struct ScrollMetrics: Equatable {
        var offset: CGFloat = 0
        var contentHeight: CGFloat = 0
        var containerHeight: CGFloat = 0

        var maxScroll: CGFloat { max(0, contentHeight - containerHeight) }
        var isScrollable: Bool { maxScroll > 2 }
    }

    var body: some View {
        if isSnapshot {
            content.fixedSize(horizontal: false, vertical: true)
        } else {
            ScrollView(.vertical, showsIndicators: false) { content }
                .scrollPosition($scrollPosition)
                .scrollIndicators(.never)
                .scrollEdgeEffectStyle(.soft, for: .bottom)
                .onScrollGeometryChange(for: ScrollMetrics.self) { geo in
                    ScrollMetrics(
                        offset: (geo.contentOffset.y * 2).rounded() / 2,
                        contentHeight: (geo.contentSize.height * 2).rounded() / 2,
                        containerHeight: (geo.containerSize.height * 2).rounded() / 2
                    )
                } action: { old, new in
                    let moved = hasMeasured && abs(new.offset - old.offset) > 0.5
                    metrics = new
                    hasMeasured = true
                    if !new.isScrollable {
                        hideTask?.cancel()
                        isVisible = false
                    } else if moved {
                        revealIndicator()
                    }
                }
                .overlay(alignment: .trailing) {
                    if metrics.isScrollable {
                        floatingScrollbar
                    }
                }
                .onDisappear {
                    hideTask?.cancel()
                    hideTask = nil
                }
        }
    }

    private var floatingScrollbar: some View {
        GeometryReader { geo in
            let trackTop: CGFloat = 10
            let trackBottom: CGFloat = 8
            let trackHeight = max(24, geo.size.height - trackTop - trackBottom)
            let maxScroll = max(1, metrics.maxScroll)
            let progress = min(max(metrics.offset / maxScroll, 0), 1)
            let overscroll: CGFloat = metrics.offset < 0
                ? -metrics.offset
                : (metrics.offset > maxScroll ? metrics.offset - maxScroll : 0)

            let visibleRatio = min(1, max(0.08, metrics.containerHeight / max(metrics.contentHeight, 1)))
            let baseThumbHeight = min(trackHeight, max(30, trackHeight * visibleRatio))
            let thumbHeight = max(18, baseThumbHeight - overscroll * 0.35)
            let travel = max(0, trackHeight - thumbHeight)
            let thumbY = progress * travel

            let expanded = isHovering || isDragging
            let thumbWidth: CGFloat = isDragging ? 6.0 : (isHovering ? 5.2 : 3.5)
            let thumbColor: Color = {
                if scheme == .dark {
                    return Color.white.opacity(isDragging ? 0.56 : (isHovering ? 0.42 : 0.28))
                } else {
                    return Color.black.opacity(isDragging ? 0.44 : (isHovering ? 0.32 : 0.22))
                }
            }()
            let rimColor: Color = scheme == .dark ? Color.white.opacity(0.18) : Color.white.opacity(0.38)
            let showTrack = isVisible && expanded

            ZStack(alignment: .topTrailing) {
                // Subtle pill track only while hovering or dragging the edge
                Capsule()
                    .fill(Color.primary.opacity(scheme == .dark ? 0.08 : 0.055))
                    .frame(width: thumbWidth + 3, height: trackHeight)
                    .padding(.top, trackTop)
                    .padding(.trailing, 2.5)
                    .opacity(showTrack ? 1 : 0)

                // Floating capsule thumb
                Capsule()
                    .fill(thumbColor)
                    .overlay {
                        Capsule().strokeBorder(rimColor, lineWidth: 0.5)
                    }
                    .frame(width: thumbWidth, height: thumbHeight)
                    .offset(y: trackTop + thumbY)
                    .padding(.trailing, 4)
                    .opacity(isVisible ? 1 : 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: isVisible ? 0.14 : 0.32), value: isVisible)
            .animation(.spring(duration: 0.22, bounce: 0.15), value: expanded)
            .animation(.easeOut(duration: 0.12), value: isDragging)
            .onHover { over in
                isHovering = over
                if over {
                    hideTask?.cancel()
                    isVisible = true
                } else if !isDragging {
                    scheduleHide(delayMs: 450)
                }
            }
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        hideTask?.cancel()
                        isVisible = true
                        isDragging = true

                        let localY = value.location.y - trackTop
                        if dragGrabOffset == nil {
                            let startY = value.startLocation.y - trackTop
                            if startY >= thumbY - 6 && startY <= thumbY + thumbHeight + 6 {
                                dragGrabOffset = startY - thumbY
                            } else {
                                dragGrabOffset = thumbHeight / 2
                            }
                        }

                        let grab = dragGrabOffset ?? (thumbHeight / 2)
                        let desiredThumbY = min(max(localY - grab, 0), travel)
                        let fraction = travel > 0 ? (desiredThumbY / travel) : 0
                        scrollPosition.scrollTo(y: fraction * maxScroll)
                    }
                    .onEnded { _ in
                        dragGrabOffset = nil
                        isDragging = false
                        if !isHovering {
                            scheduleHide(delayMs: 700)
                        }
                    }
            )
        }
        .frame(width: 14)
    }

    private func revealIndicator() {
        isVisible = true
        if !isHovering && !isDragging {
            scheduleHide(delayMs: 850)
        }
    }

    private func scheduleHide(delayMs: Int) {
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard !Task.isCancelled, !isHovering, !isDragging else { return }
            isVisible = false
        }
    }
}

// MARK: - Glass helpers

/// Liquid Glass on screen, an equivalent flat card in share images.
private struct GlassSurface: ViewModifier {
    let radius: CGFloat
    let tint: Color?
    var tintOpacity = 0.14
    var interactive = false
    @Environment(\.isSnapshot) private var isSnapshot
    @Environment(\.colorScheme) private var scheme

    private var effectiveTintOpacity: Double {
        scheme == .dark ? tintOpacity : tintOpacity * 0.42
    }

    func body(content: Content) -> some View {
        if isSnapshot {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            content
                .background {
                    shape.fill(scheme == .dark ? Color.white.opacity(0.07) : Color.white.opacity(0.80))
                    if let tint { shape.fill(tint.opacity(effectiveTintOpacity)) }
                }
                .overlay(shape.strokeBorder(Color.primary.opacity(scheme == .dark ? 0.10 : 0.06), lineWidth: 0.7))
        } else {
            content.glassEffect(glass, in: .rect(cornerRadius: radius))
        }
    }

    private var glass: Glass {
        let g = tint.map { Glass.regular.tint($0.opacity(effectiveTintOpacity)) } ?? Glass.regular
        return interactive ? g.interactive() : g
    }
}

extension View {
    func glassCard(radius: CGFloat = 22, padding: CGFloat = 14, tint: Color? = nil) -> some View {
        self.padding(padding).glassSurface(radius: radius, tint: tint)
    }

    func glassSurface(radius: CGFloat, tint: Color? = nil, tintOpacity: Double = 0.14, interactive: Bool = false) -> some View {
        modifier(GlassSurface(radius: radius, tint: tint, tintOpacity: tintOpacity, interactive: interactive))
    }
}

// MARK: - Page header

struct PageHeader: View {
    let title: String
    let symbol: String
    let colors: [Color]
    var subtitle: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 12))
                .shadow(color: colors.last!.opacity(0.4), radius: 8, y: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 22, weight: .bold, design: .rounded))
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
        }
        .padding(.trailing, headerTrailingRoom)   // room for the share & settings buttons
    }
}

// MARK: - Gauges & charts

struct RingGauge: View {
    var value: Double
    var colors: [Color]
    var lineWidth: CGFloat = 9

    var body: some View {
        let v = max(0.0, min(1.0, value))
        ZStack {
            Circle().stroke(Color.primary.opacity(0.10), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(v, 0.004))
                .stroke(AngularGradient(colors: colors + [colors.first!], center: .center),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

struct ChartSeries {
    var values: [Double]
    var color: Color
}

struct AreaChart: View {
    var series: [ChartSeries]
    var maxValue: Double?
    var minCeiling: Double = 1
    var grid = true
    var capacity = SystemMonitor.historyCapacity

    var body: some View {
        let ceiling = maxValue ?? max(minCeiling, (series.flatMap(\.values).max() ?? 0) * 1.25)
        Canvas { ctx, size in
            if grid {
                for k in 1..<4 {
                    var p = Path()
                    let y = size.height * CGFloat(k) / 4
                    p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
                    ctx.stroke(p, with: .color(.primary.opacity(0.07)), style: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
                }
            }
            for s in series where s.values.count >= 2 {
                let n = s.values.count
                func point(_ i: Int) -> CGPoint {
                    let x = size.width * CGFloat(capacity - n + i) / CGFloat(capacity - 1)
                    let y = size.height * (1 - CGFloat(min(1, s.values[i] / ceiling)))
                    return CGPoint(x: x, y: min(max(y, 1), size.height - 1))
                }
                var line = Path()
                line.move(to: point(0))
                for i in 1..<n { line.addLine(to: point(i)) }
                var area = line
                area.addLine(to: CGPoint(x: point(n - 1).x, y: size.height))
                area.addLine(to: CGPoint(x: point(0).x, y: size.height))
                area.closeSubpath()
                ctx.fill(area, with: .linearGradient(Gradient(colors: [s.color.opacity(0.38), s.color.opacity(0.02)]),
                                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                ctx.stroke(line, with: .color(s.color), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

struct StackedBar: View {
    struct Segment: Identifiable { let id = UUID(); var value: Double; var color: Color }
    var segments: [Segment]
    var height: CGFloat = 14

    var body: some View {
        GeometryReader { geo in
            let total = max(segments.reduce(0) { $0 + $1.value }, 1)
            let usable = geo.size.width - CGFloat(max(0, segments.count - 1)) * 2
            HStack(spacing: 2) {
                ForEach(segments) { s in
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(s.color.gradient)
                        .frame(width: max(0, usable * CGFloat(s.value / total)))
                }
            }
        }
        .frame(height: height)
        .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 5))
    }
}

struct StatDot: View {
    let color: Color
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(color.gradient).frame(width: 8, height: 8)
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 6)
            Text(value).fontWeight(.medium).monospacedDigit()
        }
        .font(.system(size: 12))
    }
}

struct InfoRow: View {
    let key: String
    let value: String
    var copyable = false
    @State private var copied = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(key).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(copied ? L("Copied") : value)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
                .foregroundStyle(copied ? Theme.down : .primary)
                .onTapGesture {
                    guard copyable else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(value, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
                }
        }
        .font(.system(size: 12.5))
    }
}

// MARK: - Quota reset countdown row

struct QuotaResetRow: View {
    let resetsAt: Double?
    @Environment(\.isSnapshot) private var isSnapshot

    var body: some View {
        if isSnapshot {
            row(now: Date())
        } else {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                row(now: context.date)
            }
        }
    }

    @ViewBuilder
    private func row(now: Date) -> some View {
        if let resetsAt {
            let date = Date(timeIntervalSince1970: resetsAt)
            let formatted = date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Localizer.shared.locale))
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(L("Resets: %@", formatted))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if let left = Fmt.countdown(until: date, now: now) {
                    Text(L("%@ left", left))
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .font(.caption2)
        } else {
            Text(L("Resets: %@", "—"))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - App brand mark (U6 open-bottom monitor + dual-line telemetry)

struct MonitorXBrandMark: View {
    var size: CGFloat = 42

    var body: some View {
        let radius = size * 0.28
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color(red: 0.115, green: 0.125, blue: 0.160), Color(red: 0.045, green: 0.050, blue: 0.068)],
                    startPoint: .top, endPoint: .bottom
                ))
            Canvas { ctx, sz in
                let w = sz.width, h = sz.height
                func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x / 128 * w, y: y / 128 * h) }
                let strokeW = max(1.3, (size <= 20 ? 8.0 : 5.8) / 128 * w)
                let cr = 10.5 / 128 * w

                // Open-bottom monitor frame
                var frame = Path()
                frame.move(to: pt(43, 88))
                frame.addLine(to: pt(32.5, 88))
                frame.addArc(tangent1End: pt(22, 88), tangent2End: pt(22, 77.5), radius: cr)
                frame.addLine(to: pt(22, 38.5))
                frame.addArc(tangent1End: pt(22, 28), tangent2End: pt(32.5, 28), radius: cr)
                frame.addLine(to: pt(95.5, 28))
                frame.addArc(tangent1End: pt(106, 28), tangent2End: pt(106, 38.5), radius: cr)
                frame.addLine(to: pt(106, 77.5))
                frame.addArc(tangent1End: pt(106, 88), tangent2End: pt(95.5, 88), radius: cr)
                frame.addLine(to: pt(85, 88))
                ctx.stroke(frame, with: .color(Color(red: 0.96, green: 0.97, blue: 0.985)),
                           style: StrokeStyle(lineWidth: strokeW, lineCap: .round, lineJoin: .round))

                // Floating stand bar
                var stand = Path()
                stand.move(to: pt(48, 100))
                stand.addLine(to: pt(80, 100))
                ctx.stroke(stand, with: .color(Color(red: 0.96, green: 0.97, blue: 0.985).opacity(0.45)),
                           style: StrokeStyle(lineWidth: strokeW, lineCap: .round))

                // Subtle dashed crossing baseline (when large enough)
                if size >= 28 {
                    var dash = Path()
                    dash.move(to: pt(38, 49))
                    dash.addLine(to: pt(90, 71))
                    ctx.stroke(dash, with: .color(.white.opacity(0.24)),
                               style: StrokeStyle(lineWidth: max(0.8, 3.0 / 128 * w), lineCap: .round, dash: [3.2 / 128 * w, 6.0 / 128 * w]))
                }

                // International Orange telemetry fold
                var wave = Path()
                wave.move(to: pt(37, 71))
                wave.addLine(to: pt(55.5, 45.5))
                wave.addLine(to: pt(72, 69.5))
                wave.addLine(to: pt(90.5, 43.5))
                ctx.stroke(wave, with: .color(Color(red: 1.0, green: 0.353, blue: 0.122)),
                           style: StrokeStyle(lineWidth: strokeW, lineCap: .round, lineJoin: .round))
            }
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - App icons

@MainActor
enum IconCache {
    private static var cache: [String: NSImage] = [:]
    private static let generic: NSImage = {
        NSWorkspace.shared.icon(for: .unixExecutable)
    }()

    static func icon(for appPath: String?) -> NSImage {
        guard let appPath else { return generic }
        if let i = cache[appPath] { return i }
        let img = NSWorkspace.shared.icon(forFile: appPath)
        cache[appPath] = img
        return img
    }
}

struct AppIconView: View {
    let appPath: String?
    var size: CGFloat = 26

    var body: some View {
        Image(nsImage: IconCache.icon(for: appPath))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}
