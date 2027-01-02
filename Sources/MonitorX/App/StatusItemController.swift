import AppKit

/// Owns the menu-bar item: renders live values into a compact template image and toggles the panel.
final class StatusItemController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let monitor: SystemMonitor
    private let settings: Settings
    private let panel: PanelController
    private let mainWindow: MainWindowController
    private var lastRendered: RenderedState?
    private var lastToolTip: String?
    private var lastMenuBarNeeds: (disk: Bool, sensors: Bool)?

    init(monitor: SystemMonitor, settings: Settings, panel: PanelController, mainWindow: MainWindowController) {
        self.monitor = monitor
        self.settings = settings
        self.panel = panel
        self.mainWindow = mainWindow
        super.init()

        if let b = statusItem.button {
            b.target = self
            b.action = #selector(clicked(_:))
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])
            b.imagePosition = .imageOnly
        }
        monitor.onUpdate = { [weak self] in self?.refresh() }
        monitor.codexUsage.onUpdate = { [weak self] in self?.refresh() }
        monitor.claudeUsage.onUpdate = { [weak self] in self?.refresh() }
        monitor.antigravityUsage.onUpdate = { [weak self] in self?.refresh() }
        refresh()
    }

    var button: NSStatusBarButton? { statusItem.button }

    // MARK: click handling

    @objc private func clicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: L("Open MonitorX"), action: #selector(openPanel), keyEquivalent: "").target = self
            #if !APPSTORE
            menu.addItem(withTitle: L("Check for Updates…"), action: #selector(AppDelegate.checkForUpdates), keyEquivalent: "").target = NSApp.delegate
            #endif
            menu.addItem(.separator())
            menu.addItem(withTitle: L("Quit MonitorX"), action: #selector(quit), keyEquivalent: "q").target = self
            statusItem.menu = menu
            sender.performClick(nil)
            statusItem.menu = nil
        } else if settings.menuBarClickBehavior == .mainWindow {
            mainWindow.show()
        } else {
            panel.toggle(relativeTo: sender)
        }
    }

    @objc private func openPanel() {
        mainWindow.show()
    }

    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: rendering

    private struct Segment: Equatable {
        var label: String?
        var lines: [String]
        var widthSample: String
    }

    private enum RenderedState: Equatable {
        case compactIcon
        case segments([Segment])
    }

    func refresh() {
        let wantsClaude = settings.showClaudeInMenuBar && monitor.claudeUsage.isConnected
        let wantsCodex = settings.showCodexInMenuBar
        let wantsAntigravity = settings.showAntigravityInMenuBar
        monitor.claudeUsage.setEnabled(settings.showClaudeUsage || settings.showClaudeInMenuBar)
        monitor.codexUsage.setEnabled(settings.showCodexUsage || wantsCodex)
        monitor.antigravityUsage.setEnabled(settings.showAntigravityUsage || wantsAntigravity)
        let mode = settings.quotaDisplayMode
        var segs: [Segment] = []
        let codexSegment = Segment(label: "CODEX", lines: [monitor.codexUsage.menuBarRemaining.map {
            Fmt.percent(mode.percent(fromRemaining: $0) / 100) + (monitor.codexUsage.isStale ? "*" : "")
        } ?? "–"], widthSample: "100%*")
        if wantsCodex { segs.append(codexSegment) }
        let claudeSegment = Segment(label: "CLAUDE", lines: [monitor.claudeUsage.menuBarRemaining.map {
            Fmt.percent(mode.percent(fromRemaining: $0) / 100) + (monitor.claudeUsage.isStale ? "*" : "")
        } ?? "–"], widthSample: "100%*")
        if wantsClaude { segs.append(claudeSegment) }
        let antigravitySegment = Segment(label: "AGY", lines: [monitor.antigravityUsage.menuBarRemaining.map {
            Fmt.percent(mode.percent(fromRemaining: $0) / 100) + (monitor.antigravityUsage.isStale ? "*" : "")
        } ?? "–"], widthSample: "100%*")
        if wantsAntigravity { segs.append(antigravitySegment) }
        if settings.showCPU {
            segs.append(Segment(label: "CPU", lines: [Fmt.percent(monitor.cpu.total)], widthSample: "100%"))
        }
        if settings.showMemory {
            segs.append(Segment(label: "MEM", lines: [Fmt.percent(monitor.mem.usedFraction)], widthSample: "100%"))
        }
        if settings.showNetwork {
            segs.append(Segment(label: nil,
                                lines: ["↓ " + Fmt.rateCompact(monitor.net.downRate), "↑ " + Fmt.rateCompact(monitor.net.upRate)],
                                widthSample: "↓ 999M"))
        }
        if settings.showDisk {
            segs.append(Segment(label: nil,
                                lines: ["R " + Fmt.rateCompact(monitor.disk.readRate), "W " + Fmt.rateCompact(monitor.disk.writeRate)],
                                widthSample: "R 999M"))
        }
        let wantsTemp = Edition.hasSensors && settings.showTemperature
        let wantsFan = Edition.hasSensors && settings.showFan
        if wantsTemp {
            segs.append(Segment(label: "TEMP", lines: [monitor.sensors.cpuTemp.map { "\(Int($0.rounded()))°" } ?? "–"],
                                widthSample: "100°"))
        }
        if wantsFan, !monitor.sensors.fans.isEmpty || monitor.sensors.cpuTemp == nil {
            segs.append(Segment(label: "FAN", lines: [monitor.sensors.fans.map(\.rpm).max().map { "\(Int($0))" } ?? "–"],
                                widthSample: "8888"))
        }

        guard let button = statusItem.button else { return }
        // macOS owns status-item placement. Use a square item on camera-housing
        // displays by default to leave space in the narrow menu-bar area.
        let screen = button.window?.screen ?? NSScreen.main
        let compact = settings.menuBarAppearance == .compact ||
            (settings.menuBarAppearance == .automatic && (screen?.safeAreaInsets.top ?? 0) > 0)

        let nextRendered: RenderedState
        let diskShownInBar: Bool
        let sensorsShownInBar: Bool
        if compact && (wantsCodex || wantsClaude || wantsAntigravity) && settings.menuBarAppearance != .compact {
            // Keep the requested quota visible while omitting wider system metrics on a notched screen.
            nextRendered = .segments(
                (wantsCodex ? [codexSegment] : []) +
                (wantsClaude ? [claudeSegment] : []) +
                (wantsAntigravity ? [antigravitySegment] : [])
            )
            diskShownInBar = false
            sensorsShownInBar = false
        } else if segs.isEmpty || compact {
            nextRendered = .compactIcon
            diskShownInBar = false
            sensorsShownInBar = false
        } else {
            nextRendered = .segments(segs)
            diskShownInBar = settings.showDisk
            sensorsShownInBar = wantsTemp || wantsFan
        }

        if lastMenuBarNeeds?.disk != diskShownInBar || lastMenuBarNeeds?.sensors != sensorsShownInBar {
            lastMenuBarNeeds = (diskShownInBar, sensorsShownInBar)
            monitor.setMenuBarNeeds(disk: diskShownInBar, sensors: sensorsShownInBar)
        }

        if nextRendered != lastRendered {
            lastRendered = nextRendered
            switch nextRendered {
            case .compactIcon:
                statusItem.length = NSStatusItem.squareLength
                button.image = Self.compactMenuBarIcon
            case .segments(let visibleSegs):
                statusItem.length = NSStatusItem.variableLength
                button.image = Self.render(visibleSegs)
            }
        }

        var tip = L("CPU %1$@ · Memory %2$@ · ↓%3$@ ↑%4$@",
                    Fmt.percent(monitor.cpu.total), Fmt.percent(monitor.mem.usedFraction),
                    Fmt.rate(monitor.net.downRate), Fmt.rate(monitor.net.upRate))
        let dateStyle = Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Localizer.shared.locale)
        if wantsCodex {
            var lines = [L("Codex Usage")]
            for bucket in monitor.codexUsage.buckets {
                lines.append(bucket.title)
                for window in bucket.windows {
                    lines.append(window.duration + " · " + mode.label(fromRemaining: window.remaining))
                    if let reset = window.resetsAt {
                        lines.append(L("Resets: %@", Fmt.resetSummary(reset)))
                    }
                }
            }
            if monitor.codexUsage.errorKey != nil { lines.append(monitor.codexUsage.errorMessage) }
            else if monitor.codexUsage.isStale && monitor.codexUsage.updatedAt != nil { lines.append(L("Last reading (may be outdated)")) }
            if let date = monitor.codexUsage.updatedAt {
                lines.append(L("Updated: %@", date.formatted(dateStyle)))
            }
            tip += "\n\n" + lines.joined(separator: "\n")
        }
        if wantsClaude {
            var lines = [L("Claude Usage")]
            for window in monitor.claudeUsage.windows {
                lines.append(window.duration + " · " + mode.label(fromRemaining: window.remaining))
                if let reset = window.resetsAt {
                    lines.append(L("Resets: %@", Date(timeIntervalSince1970: reset).formatted(dateStyle)))
                }
            }
            if let snapshot = monitor.claudeUsage.snapshot {
                if monitor.claudeUsage.isStale { lines.append(L("Last reading (may be outdated)")) }
                lines.append(L("Updated: %@", Date(timeIntervalSince1970: snapshot.updatedAt).formatted(dateStyle)))
            } else { lines.append(Edition.isAppStore ? L("Connect a quota snapshot file to view usage.") : L("Start a Claude Code conversation to update usage.")) }
            tip += "\n\n" + lines.joined(separator: "\n")
        }
        if wantsAntigravity {
            var lines = [L("Antigravity Usage")]
            for group in monitor.antigravityUsage.groups {
                lines.append(group.name)
                for bucket in group.buckets {
                    lines.append(bucket.duration + " · " + mode.label(fromRemaining: bucket.remainingPercent))
                    if let reset = bucket.resetsAt {
                        lines.append(L("Resets: %@", Fmt.resetSummary(reset)))
                    }
                }
            }
            if monitor.antigravityUsage.errorKey != nil { lines.append(monitor.antigravityUsage.errorMessage) }
            else if monitor.antigravityUsage.isStale && monitor.antigravityUsage.updatedAt != nil { lines.append(L("Last reading (may be outdated)")) }
            if let date = monitor.antigravityUsage.updatedAt {
                lines.append(L("Updated: %@", date.formatted(dateStyle)))
            }
            tip += "\n\n" + lines.joined(separator: "\n")
        }
        if tip != lastToolTip {
            lastToolTip = tip
            button.toolTip = tip
        }
    }

    /// Monochrome template glyph matching the U6 open-bottom monitor mark for compact menu-bar mode.
    private static let compactMenuBarIcon: NSImage = {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: true) { rect in
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: x / 128 * rect.width, y: y / 128 * rect.height)
            }
            let ctx = NSGraphicsContext.current!.cgContext
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)

            let frame = CGMutablePath()
            let cr = 12.0 / 128 * rect.width
            frame.move(to: pt(42, 92))
            frame.addLine(to: pt(28, 92))
            frame.addArc(tangent1End: pt(14, 92), tangent2End: pt(14, 78), radius: cr)
            frame.addLine(to: pt(14, 34))
            frame.addArc(tangent1End: pt(14, 20), tangent2End: pt(28, 20), radius: cr)
            frame.addLine(to: pt(100, 20))
            frame.addArc(tangent1End: pt(114, 20), tangent2End: pt(114, 34), radius: cr)
            frame.addLine(to: pt(114, 78))
            frame.addArc(tangent1End: pt(114, 92), tangent2End: pt(100, 92), radius: cr)
            frame.addLine(to: pt(86, 92))
            ctx.addPath(frame)
            ctx.setLineWidth(1.45)
            ctx.strokePath()

            let stand = CGMutablePath()
            stand.move(to: pt(46, 108))
            stand.addLine(to: pt(82, 108))
            ctx.addPath(stand)
            ctx.setLineWidth(1.45)
            ctx.strokePath()

            let wave = CGMutablePath()
            wave.move(to: pt(34, 72))
            wave.addLine(to: pt(54, 42))
            wave.addLine(to: pt(73, 70))
            wave.addLine(to: pt(94, 40))
            ctx.addPath(wave)
            ctx.setLineWidth(1.55)
            ctx.strokePath()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "MonitorX"
        return img
    }()

    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
    private static let smallFont = NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold)
    private static let labelFont = NSFont.systemFont(ofSize: 7.5, weight: .bold)

    private static func render(_ segs: [Segment]) -> NSImage {
        let valueFont = Self.valueFont
        let smallFont = Self.smallFont
        let labelFont = Self.labelFont
        let height: CGFloat = 22
        let gap: CGFloat = 9

        func width(of s: String, _ f: NSFont) -> CGFloat {
            ceil((s as NSString).size(withAttributes: [.font: f]).width)
        }
        let widths = segs.map { seg -> CGFloat in
            let f = seg.lines.count > 1 ? smallFont : valueFont
            return max(width(of: seg.widthSample, f), seg.label.map { width(of: $0, labelFont) } ?? 0)
        }
        let total = widths.reduce(0, +) + gap * CGFloat(segs.count - 1)

        let image = NSImage(size: NSSize(width: total, height: height), flipped: false) { _ in
            var x: CGFloat = 0
            for (i, seg) in segs.enumerated() {
                let w = widths[i]
                func draw(_ s: String, font: NSFont, y: CGFloat, alignRight: Bool = false, alpha: CGFloat = 1) {
                    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black.withAlphaComponent(alpha)]
                    let sw = (s as NSString).size(withAttributes: attrs).width
                    (s as NSString).draw(at: NSPoint(x: alignRight ? x + w - sw : x + (w - sw) / 2, y: y), withAttributes: attrs)
                }
                if let label = seg.label {
                    draw(label, font: labelFont, y: 12.5, alpha: 0.7)
                    draw(seg.lines[0], font: valueFont, y: 0.5)
                } else {
                    draw(seg.lines[0], font: smallFont, y: 10.5, alignRight: true)
                    draw(seg.lines[1], font: smallFont, y: 0, alignRight: true)
                }
                x += w + gap
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
