import SwiftUI

/// UI state that must survive the panel being hidden.
@Observable
final class PanelState {
    var isOpen = false
    var tab: Tab = .overview
    #if !APPSTORE
    var showsUpdates = false
    #endif
    /// Set while a dialog of ours (e.g. the save panel) is up, so clicks in it don't close the panel.
    var isPresentingDialog = false
}

struct RootView: View {
    @Environment(Settings.self) private var settings
    @Environment(SystemMonitor.self) private var monitor
    @Environment(PanelState.self) private var state
    @Environment(\.colorScheme) private var scheme
    @Namespace private var tabNS
    @State private var hoveredTab: Tab?
    @State private var tabBarSize: CGSize = .zero
    @State private var tabDragX: CGFloat?
    @State private var tabDragStretch: CGFloat = 1.0
    @State private var toast: Toast?

    private struct Toast: Equatable {
        let text: String
        let ok: Bool
        var busy = false
        /// File to reveal in Finder when the toast is clicked.
        var file: URL?
        let id = UUID()
    }

    private var tab: Tab { state.tab }

    var body: some View {
        // While the panel is hidden the whole tree is dropped so SwiftUI does no work on every sample.
        if state.isOpen {
            #if !APPSTORE
            @Bindable var state = state
            #endif
            GeometryReader { geometry in
                content.environment(\.monitoringWidth, geometry.size.width)
            }
            .onAppear { monitor.setActiveTab(state.tab) }
            .onChange(of: state.tab) { _, newTab in monitor.setActiveTab(newTab) }
            #if !APPSTORE
            .sheet(isPresented: $state.showsUpdates) { UpdateView() }
            #endif
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var content: some View {
        ZStack(alignment: .topTrailing) {
            // Soft ambient tint that follows the current page (restrained in Light Mode, luminous in Dark Mode).
            LinearGradient(
                colors: [tab.accent.opacity(scheme == .dark ? 0.18 : 0.09), .clear],
                startPoint: .top,
                endPoint: UnitPoint(x: 0.5, y: scheme == .dark ? 0.48 : 0.36)
            )
            .ignoresSafeArea()
            .animation(.smooth(duration: 0.5), value: tab)

            tab.page(go: select)
            .id(tab)
            // Drag anywhere that isn't a control to move the panel.
            .gesture(WindowDragGesture())
            .transition(.opacity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .bottom, spacing: 0) { tabBar }
            .overlay(alignment: .bottom) {
                if let toast { toastView(toast) }
            }

            HStack(spacing: 8) {
                shareMenu
                settingsMenu
            }
            .padding(.top, 16).padding(.trailing, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.locale, Localizer.shared.locale)
        .environment(\.layoutDirection, Localizer.shared.layoutDirection)
    }

    private func select(_ t: Tab) {
        withAnimation(.spring(duration: 0.34, bounce: 0.22)) { state.tab = t }
    }

    // MARK: tab bar

    @ViewBuilder
    private var tabBar: some View {
        if #available(macOS 26.0, *) {
            nativeLiquidGlassTabBar
        } else {
            fallbackTabBar
        }
    }

    /// Native macOS 26 Liquid Glass floating tab bar with continuous grab-and-drag scrubbing.
    @available(macOS 26.0, *)
    private var nativeLiquidGlassTabBar: some View {
        let tabs = Tab.available
        let count = max(1, tabs.count)
        let selectedIndex = tabs.firstIndex(of: tab) ?? 0
        let slotWidth = tabBarSize.width > 0 ? tabBarSize.width / CGFloat(count) : 0
        let isDragging = tabDragX != nil
        let lensCenterX: CGFloat = {
            guard slotWidth > 0 else { return 0 }
            if let x = tabDragX {
                return min(max(x, slotWidth / 2), max(slotWidth / 2, tabBarSize.width - slotWidth / 2))
            }
            return (CGFloat(selectedIndex) + 0.5) * slotWidth
        }()

        return ZStack(alignment: .leading) {
            // Subtle hover pill for unselected tab when not dragging
            if !isDragging, let hovered = hoveredTab, hovered != tab,
               let hi = tabs.firstIndex(of: hovered), slotWidth > 0 {
                Capsule()
                    .fill(Color.primary.opacity(0.06))
                    .frame(width: slotWidth, height: max(0, tabBarSize.height))
                    .offset(x: CGFloat(hi) * slotWidth)
                    .allowsHitTesting(false)
            }

            // Sliding specular selection pill (sits cleanly behind sharp icons on top of the Liquid Glass bar)
            if slotWidth > 0 {
                Capsule()
                    .fill(tab.accent.opacity(isDragging ? 0.24 : 0.18))
                    .overlay {
                        Capsule()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(isDragging ? 0.55 : 0.32), tab.accent.opacity(0.18)],
                                    startPoint: .top, endPoint: .bottom
                                ),
                                lineWidth: isDragging ? 1.0 : 0.75
                            )
                    }
                    .shadow(color: tab.accent.opacity(isDragging ? 0.28 : 0.10), radius: isDragging ? 8 : 3, y: isDragging ? 2 : 1)
                    .frame(width: slotWidth, height: max(0, tabBarSize.height))
                    .scaleEffect(x: isDragging ? tabDragStretch : 1.0, y: isDragging ? 1.08 : 1.0)
                    .offset(x: lensCenterX - slotWidth / 2)
                    .animation(
                        isDragging
                            ? .interactiveSpring(response: 0.15, dampingFraction: 0.82)
                            : .spring(duration: 0.34, bounce: 0.24),
                        value: lensCenterX
                    )
                    .animation(.spring(duration: 0.22, bounce: 0.22), value: isDragging)
                    .allowsHitTesting(false)
            }

            // Sharp foreground tab icons & labels
            HStack(spacing: 0) {
                ForEach(tabs) { t in
                    let isSelected = tab == t
                    VStack(spacing: 3) {
                        Image(systemName: t.symbol)
                            .font(.system(size: 14.5, weight: .semibold))
                            .scaleEffect(isSelected && isDragging ? 1.08 : 1.0)
                            .symbolEffect(.bounce.down, value: isSelected && !isDragging)
                        Text(t.title)
                            .font(.system(size: 9.2, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(isSelected ? t.accent : (hoveredTab == t ? Color.primary : Color.secondary))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                }
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { tabBarSize = $0 }
        .contentShape(Capsule())
        .onContinuousHover { phase in
            switch phase {
            case .active(let loc):
                guard slotWidth > 0 else { return }
                let idx = min(max(Int(loc.x / slotWidth), 0), tabs.count - 1)
                let target = tabs[idx]
                if hoveredTab != target {
                    withAnimation(.easeOut(duration: 0.12)) { hoveredTab = target }
                }
            case .ended:
                withAnimation(.easeOut(duration: 0.12)) { hoveredTab = nil }
            }
        }
        .highPriorityGesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    guard slotWidth > 0 else { return }
                    let x = min(max(value.location.x, 0), tabBarSize.width)
                    let speed = abs(value.velocity.width)
                    tabDragStretch = min(1.12, 1.04 + speed / 3800)
                    tabDragX = x
                    let idx = min(max(Int(x / slotWidth), 0), tabs.count - 1)
                    let target = tabs[idx]
                    if target != state.tab {
                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                        select(target)
                    }
                }
                .onEnded { value in
                    if slotWidth > 0 {
                        let x = min(max(value.location.x, 0), tabBarSize.width)
                        let idx = min(max(Int(x / slotWidth), 0), tabs.count - 1)
                        let target = tabs[idx]
                        if target != state.tab { select(target) }
                    }
                    withAnimation(.spring(duration: 0.34, bounce: 0.24)) {
                        tabDragX = nil
                        tabDragStretch = 1.0
                    }
                }
        )
        .padding(5)
        .glassEffect(.regular.interactive(), in: .capsule)
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
        .padding(.top, 6)
    }

    private var fallbackTabBar: some View {
        HStack(spacing: 2) {
            ForEach(Tab.available) { t in
                Button { select(t) } label: {
                    VStack(spacing: 3) {
                        Image(systemName: t.symbol).font(.system(size: 14.5, weight: .semibold))
                        Text(t.title).font(.system(size: 9.2, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(tab == t ? t.accent : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background {
                        if tab == t {
                            Capsule().fill(t.accent.opacity(0.18))
                                .matchedGeometryEffect(id: "sel", in: tabNS)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
        .background(.ultraThinMaterial, in: .capsule)
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75))
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
        .padding(.top, 6)
    }

    // MARK: share

    private var shareMenu: some View {
        Menu {
            Section(L("This Page")) {
                Button { share(all: false, save: false) } label: { Label(L("Copy to Clipboard"), systemImage: "doc.on.doc") }
                Button { share(all: false, save: true) } label: { Label(L("Save as Image…"), systemImage: "square.and.arrow.down") }
                Button { shareText(all: false, save: false) } label: { Label(L("Copy as Text"), systemImage: "doc.plaintext") }
                Button { shareText(all: false, save: true) } label: { Label(L("Save as Text…"), systemImage: "document") }
            }
            Section(L("All Pages")) {
                Button { share(all: true, save: false) } label: { Label(L("Copy to Clipboard"), systemImage: "doc.on.doc") }
                Button { share(all: true, save: true) } label: { Label(L("Save as Image…"), systemImage: "square.and.arrow.down") }
                Button { shareText(all: true, save: false) } label: { Label(L("Copy as Text"), systemImage: "doc.plaintext") }
                Button { shareText(all: true, save: true) } label: { Label(L("Save as Text…"), systemImage: "document") }
            }
        } label: {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 13, weight: .bold))
                .offset(y: -1)
                .frame(width: 30, height: 30)
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .glassEffect(.regular.interactive(), in: .circle)
        .fixedSize()
        .help(L("Share"))
    }

    /// Shares a fixed text snapshot of the chosen pages.
    private func shareText(all: Bool, save: Bool) {
        let date = Date()
        // Capture the text now, so sampling while the save dialog is open cannot change the export.
        let text = TextSnapshot.report(tabs: all ? Tab.available : [tab], monitor: monitor, settings: settings, date: date)
        guard save else {
            let ok = TextSnapshot.copy(text)
            return show(Toast(text: ok ? L("Text copied to clipboard") : L("Couldn't copy the text"), ok: ok))
        }
        withAnimation(.smooth) { toast = nil }
        state.isPresentingDialog = true
        Snapshot.saveText(text, name: all ? L("All Pages") : tab.title, date: date) { result in
            state.isPresentingDialog = false
            switch result {
            case .saved(let url): show(Toast(text: L("Saved “%@”", url.lastPathComponent), ok: true, file: url))
            case .failed: show(Toast(text: L("Couldn't save the text"), ok: false))
            case .cancelled: break
            }
        }
    }

    /// Renders the current page (or every page as one collage), then copies it or saves it as a PNG.
    private func share(all: Bool, save: Bool) {
        // Rendering takes a moment (seconds for all pages on Intel), so say so first and render on the next pass.
        // No animation: the main thread is busy while rendering, so a transition would freeze half-way.
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { toast = Toast(text: L("Creating image…"), ok: true, busy: true) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { render(all: all, save: save) }
    }

    private func render(all: Bool, save: Bool) {
        let ctx = Snapshot.Context(monitor: monitor, settings: settings)
        guard let image = all ? Snapshot.allPages(ctx) : Snapshot.page(tab, ctx) else {
            return show(Toast(text: L("Couldn't create the image"), ok: false))
        }
        guard save else {
            let ok = Snapshot.copy(image)
            return show(Toast(text: ok ? L("Image copied to clipboard") : L("Couldn't copy the image"), ok: ok))
        }
        withAnimation(.smooth) { toast = nil }
        state.isPresentingDialog = true
        Snapshot.save(image, name: all ? L("All Pages") : tab.title, date: ctx.date) { result in
            state.isPresentingDialog = false
            switch result {
            case .saved(let url): show(Toast(text: L("Saved “%@”", url.lastPathComponent), ok: true, file: url))
            case .failed: show(Toast(text: L("Couldn't save the image"), ok: false))
            case .cancelled: break
            }
        }
    }

    private func show(_ t: Toast) {
        withAnimation(.snappy) { toast = t }
        DispatchQueue.main.asyncAfter(deadline: .now() + (t.file == nil ? 2 : 3.5)) {
            if toast == t { withAnimation(.smooth) { toast = nil } }
        }
    }

    private func toastView(_ t: Toast) -> some View {
        HStack(spacing: 7) {
            if t.busy {
                ProgressView().controlSize(.mini)
            } else {
                Image(systemName: t.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(t.ok ? Theme.down : .orange)
            }
            Text(t.text).lineLimit(1).truncationMode(.middle)
            if t.file != nil {
                Text(L("Show in Finder")).foregroundStyle(Theme.cpu)
            }
        }
        .font(.system(size: 12, weight: .semibold))
        .padding(.horizontal, 14).padding(.vertical, 9)
        .glassEffect(.regular, in: .capsule)
        .contentShape(.capsule)
        .onTapGesture {
            if let file = t.file { NSWorkspace.shared.activateFileViewerSelecting([file]) }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 84)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: settings

    private var settingsMenu: some View {
        SettingsMenu(hasFans: !monitor.sensors.fans.isEmpty)
    }
}

/// Kept as its own view so the open menu is not rebuilt (and its submenu closed/flickering) on every sampling tick.
private struct SettingsMenu: View {
    @Environment(Settings.self) private var settings
    let hasFans: Bool

    var body: some View {
        @Bindable var s = settings
        @Bindable var loc = Localizer.shared
        return Menu {
            Section(L("Show in Menu Bar")) {
                Picker(selection: $s.menuBarAppearance) {
                    Text(L("Automatic")).tag(MenuBarAppearance.automatic)
                    Text(L("Icon Only")).tag(MenuBarAppearance.compact)
                    Text(L("Live Metrics")).tag(MenuBarAppearance.detailed)
                } label: { Text(L("Menu Bar Appearance")) }
                Toggle(L("CPU"), isOn: $s.showCPU)
                Toggle(L("Memory"), isOn: $s.showMemory)
                Toggle(L("Network Speed"), isOn: $s.showNetwork)
                Toggle(L("Disk Activity"), isOn: $s.showDisk)
                Toggle(L("Codex Usage"), isOn: $s.showCodexInMenuBar)
                Toggle(L("Claude Usage"), isOn: $s.showClaudeInMenuBar)
                Toggle(L("Antigravity Usage"), isOn: $s.showAntigravityInMenuBar)
                Picker(selection: $s.quotaDisplayMode) {
                    Text(L("Remaining")).tag(QuotaDisplayMode.remaining)
                    Text(L("Used")).tag(QuotaDisplayMode.used)
                } label: { Text(L("Quota Display")) }
                if Edition.hasSensors {
                    Toggle(L("CPU Temperature"), isOn: $s.showTemperature)
                    if hasFans || s.showFan {   // fanless Macs have nothing to show
                        Toggle(L("Fan Speed"), isOn: $s.showFan)
                    }
                }
            }
            Section {
                Picker(selection: $s.menuBarClickBehavior) {
                    Text(L("Quick Panel")).tag(MenuBarClickBehavior.quickPanel)
                    Text(L("Main Window")).tag(MenuBarClickBehavior.mainWindow)
                } label: { Text(L("Menu Bar Click Behavior")) }
                Toggle(L("Show Codex Usage"), isOn: $s.showCodexUsage)
                Toggle(L("Show Claude Usage"), isOn: $s.showClaudeUsage)
                Toggle(L("Show Antigravity Usage"), isOn: $s.showAntigravityUsage)
                if Edition.hasAgentTokens {
                    Toggle(L("Show Agent Tokens"), isOn: $s.showAgentTokens)
                }
                Picker(selection: $loc.language) {
                    ForEach(AppLanguage.allCases) { Text($0.nativeName).tag($0) }
                } label: {
                    Label(L("Language"), systemImage: "globe")
                }
                .pickerStyle(.menu)
                Toggle(L("Launch at Login"), isOn: Binding(get: { s.launchAtLogin }, set: { s.setLaunchAtLogin($0) }))
            }
            #if !APPSTORE
            Button {
                (NSApp.delegate as? AppDelegate)?.checkForUpdates()
            } label: {
                Label(L("Check for Updates…"), systemImage: "arrow.down.circle")
            }
            #endif
            Button(L("Quit MonitorX")) { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .bold))
                .frame(width: 30, height: 30)
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .glassEffect(.regular.interactive(), in: .circle)
        .fixedSize()
    }
}

extension Tab {
    /// The page shown for this tab (also used to render share images).
    @MainActor @ViewBuilder
    func page(go: @escaping (Tab) -> Void) -> some View {
        switch self {
        case .overview: OverviewView(go: go)
        case .tokens: TokensView()
        case .cpu: CPUView()
        case .memory: MemoryView()
        case .network: NetworkView()
        case .disk: DiskView()
        case .sensors: SensorsView()
        case .hardware: HardwareView()
        }
    }
}
