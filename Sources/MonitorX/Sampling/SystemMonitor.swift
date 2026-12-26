import Foundation
import AppKit
import Observation

@Observable
final class SystemMonitor {
    let codexUsage = CodexUsageMonitor()
    let claudeUsage = ClaudeUsageMonitor()
    let antigravityUsage = AntigravityUsageMonitor()
    let agentTokens = AgentTokenMonitor()
    static let historyCapacity = 60

    // Published state (main thread)
    var cpu = CPUStats()
    var mem = MemStats()
    var net = NetStats()
    var disk = DiskStats()
    var battery: BatteryInfo?
    var sensors = SensorInfo()
    var hardware = HardwareLoader.quick()

    var cpuHistory: [Double] = []
    var memHistory: [Double] = []
    var netDownHistory: [Double] = []
    var netUpHistory: [Double] = []
    var diskReadHistory: [Double] = []
    var diskWriteHistory: [Double] = []

    /// Empty in the App Store edition (the sandbox does not allow inspecting other processes).
    var groups: [ProcessGroup] = []
    var processesReady = false

    /// Called on the main thread after every system sample (used to refresh the menu-bar image).
    @ObservationIgnored var onUpdate: (() -> Void)?

    // Background state
    @ObservationIgnored private let queue = DispatchQueue(label: "monitorx.sampler", qos: .utility)
    @ObservationIgnored private var timer: DispatchSourceTimer?
    @ObservationIgnored private let cpuSampler = CPUSampler()
    @ObservationIgnored private let memSampler = MemorySampler()
    @ObservationIgnored private let netSampler = NetworkSampler()
    @ObservationIgnored private let diskSampler = DiskSampler()
    @ObservationIgnored private var tickCount = 0
    @ObservationIgnored private var detailActive = false
    @ObservationIgnored private var activeTab: Tab = .overview
    enum DetailSurface: Hashable { case panel, mainWindow }
    @ObservationIgnored private var detailSurfaces: Set<DetailSurface> = []
    @ObservationIgnored private var menuBarSensors = false
    @ObservationIgnored private var menuBarDisk = false
    @ObservationIgnored private var hasBatterySample = false
    @ObservationIgnored private var mountObservers: [NSObjectProtocol] = []

    #if !APPSTORE
    @ObservationIgnored private let procSampler = ProcessSampler()
    @ObservationIgnored private let netstat = NetstatSampler()
    @ObservationIgnored private let smc = SMCReader()
    @ObservationIgnored private var detailTimer: DispatchSourceTimer?
    @ObservationIgnored private var netstatActive = false
    @ObservationIgnored private var latestEntries: [ProcessEntry] = []
    @ObservationIgnored private var latestNet: NetstatSampler.Rates = [:]
    #endif

    init() {
        // system_profiler / registry lookups are slow; fill in model, GPU, serial asynchronously.
        let base = hardware
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let full = HardwareLoader.detailed(base: base)
            DispatchQueue.main.async { self?.hardware = full }
        }
        let nc = NSWorkspace.shared.notificationCenter
        let invalidate: (Notification) -> Void = { [weak self] _ in
            self?.queue.async { self?.diskSampler.invalidateVolumes() }
        }
        mountObservers = [
            nc.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: nil, using: invalidate),
            nc.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: nil, using: invalidate),
        ]
    }

    deinit {
        let nc = NSWorkspace.shared.notificationCenter
        for o in mountObservers { nc.removeObserver(o) }
    }

    func start() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: .seconds(2), leeway: .milliseconds(500))
        t.setEventHandler { [weak self] in self?.tick() }
        timer = t
        t.resume()
    }

    private func rescheduleMainTimer() {
        // Tighter cadence leeway while visible; generous coalescing leeway while idle in menu bar.
        let leeway: DispatchTimeInterval = detailActive ? .milliseconds(150) : .milliseconds(500)
        timer?.schedule(deadline: .now() + .seconds(2), repeating: .seconds(2), leeway: leeway)
    }

    /// Sample details while either monitoring surface is visible, even when the other is closed.
    func setDetailActive(_ visible: Bool, source: DetailSurface = .panel) {
        queue.async { [self] in
            if visible { detailSurfaces.insert(source) } else { detailSurfaces.remove(source) }
            let active = !detailSurfaces.isEmpty
            guard detailActive != active else { return }
            detailActive = active
            rescheduleMainTimer()
            updateDetailPolling()
            if active {
                // Immediately refresh UI-only metrics (volumes, battery, sensors) when opened.
                tick()
            }
            DispatchQueue.main.async { [weak self] in
                self?.agentTokens.setEnabled(active && Edition.hasAgentTokens)
            }
        }
    }

    /// Narrow process, netstat, volume, and full-SMC polling to only what the active tab displays.
    func setActiveTab(_ tab: Tab) {
        queue.async { [self] in
            guard activeTab != tab else { return }
            activeTab = tab
            guard detailActive else { return }
            updateDetailPolling()
            if tab == .sensors || tab == .disk || tab == .network || tab == .overview {
                tick()
            }
        }
    }

    /// Menu bar visibility hints so idle ticks skip sensors and disk I/O when not displayed.
    func setMenuBarNeeds(disk: Bool, sensors: Bool) {
        queue.async { [self] in
            menuBarDisk = disk
            menuBarSensors = sensors
        }
    }

    /// The menu bar shows a temperature or fan speed: read the (few, cheap) overview sensors every tick.
    func setMenuBarSensors(_ on: Bool) {
        queue.async { [self] in menuBarSensors = on }
    }

    func shutdown() {
        timer?.cancel()
        timer = nil
        #if !APPSTORE
        detailTimer?.cancel()
        detailTimer = nil
        #endif
        codexUsage.shutdown()
        claudeUsage.shutdown()
        antigravityUsage.shutdown()
        agentTokens.shutdown()
    }

    #if !APPSTORE
    private var tabNeedsProcesses: Bool {
        switch activeTab {
        case .overview, .cpu, .memory, .network, .disk: true
        case .tokens, .sensors, .hardware: false
        }
    }

    private var tabNeedsNetstat: Bool {
        activeTab == .overview || activeTab == .network
    }

    private func updateDetailPolling() {
        let wantsProcs = detailActive && tabNeedsProcesses
        let wantsNet = detailActive && tabNeedsNetstat
        if !wantsProcs {
            detailTimer?.cancel()
            detailTimer = nil
            netstatActive = false
            latestNet = [:]
            return
        }
        if !wantsNet {
            netstatActive = false
            latestNet = [:]
        } else if !netstatActive {
            netstatActive = true
            netstat.reset()
            _ = netstat.sample()
        }
        if detailTimer == nil {
            _ = procSampler.sample()          // baselines for the rate calculations
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now() + 1.0, repeating: .seconds(3), leeway: .milliseconds(250))
            t.setEventHandler { [weak self] in self?.sampleProcesses() }
            detailTimer = t
            t.resume()
        }
    }
    #else
    private func updateDetailPolling() {}
    #endif

    // MARK: sampling

    private func tick() {
        tickCount += 1
        let cpu = cpuSampler.sample()
        let mem = memSampler.sample(includeDetails: detailActive)
        let needsIP = detailActive && (activeTab == .overview || activeTab == .network)
        let net = netSampler.sample(includeIP: needsIP)
        let needsVolumes = detailActive && (activeTab == .overview || activeTab == .disk)
        let needsDiskIO = detailActive || menuBarDisk
        let disk = diskSampler.sample(refreshVolumes: needsVolumes, sampleIO: needsDiskIO)

        var battery: BatteryInfo?? = nil
        var sensors: SensorInfo? = nil

        // Battery is never shown in the menu bar; only read while visible (and every 10s thereafter).
        if detailActive && (!hasBatterySample || tickCount % 5 == 1) {
            battery = .some(BatteryReader.read())
            hasBatterySample = true
        }

        #if !APPSTORE
        let needsAllSensors = detailActive && activeTab == .sensors
        let needsOverviewSensors = (detailActive && activeTab == .overview) || menuBarSensors
        if needsAllSensors || needsOverviewSensors {
            sensors = smc?.readSensors(all: needsAllSensors)
        }
        #endif

        DispatchQueue.main.async { [self] in
            self.cpu = cpu; self.mem = mem; self.net = net; self.disk = disk
            if let battery { self.battery = battery }
            if let sensors { self.sensors = sensors }
            push(&cpuHistory, cpu.total)
            push(&memHistory, mem.usedFraction)
            push(&netDownHistory, net.downRate)
            push(&netUpHistory, net.upRate)
            if needsDiskIO {
                push(&diskReadHistory, disk.readRate)
                push(&diskWriteHistory, disk.writeRate)
            }
            onUpdate?()
        }
    }

    #if !APPSTORE
    private func sampleProcesses() {
        guard detailActive, tabNeedsProcesses else { return }
        latestEntries = procSampler.sample()
        latestNet = tabNeedsNetstat ? netstat.sample() : [:]
        publishGroups()
    }

    private func publishGroups() {
        guard detailActive, tabNeedsProcesses else { return }
        var byKey: [String: ProcessGroup] = [:]
        byKey.reserveCapacity(latestEntries.count / 2 + 8)
        var known = Set<Int32>(minimumCapacity: latestEntries.count)
        // Some processes (e.g. a browser whose bundle was updated on disk) have no readable path; fold them into
        // the app whose main executable shares their name.
        var appByName: [String: (key: String, path: String)] = [:]
        for e in latestEntries where e.appPath != nil && e.name == e.groupName { appByName[e.name] = (e.groupKey, e.appPath!) }
        for var e in latestEntries {
            known.insert(e.pid)
            if e.appPath == nil, let app = appByName[e.name] { e.groupKey = app.key; e.appPath = app.path }
            if let r = latestNet[e.pid] { e.netIn = r.inRate; e.netOut = r.outRate }
            byKey[e.groupKey, default: ProcessGroup(id: e.groupKey, name: e.groupName, appPath: e.appPath, members: [])].members.append(e)
        }
        // Network-only processes we couldn't otherwise see.
        for (pid, r) in latestNet where !known.contains(pid) {
            var e = ProcessSampler.makeEntry(pid: pid, name: r.name, path: "")
            e.netIn = r.inRate; e.netOut = r.outRate
            byKey[e.groupKey, default: ProcessGroup(id: e.groupKey, name: e.groupName, appPath: nil, members: [])].members.append(e)
        }
        let result = Array(byKey.values)
        DispatchQueue.main.async { [self] in
            groups = result
            processesReady = true
        }
    }
    #endif

    private func push(_ arr: inout [Double], _ v: Double) {
        arr.append(v)
        if arr.count > Self.historyCapacity { arr.removeFirst(arr.count - Self.historyCapacity) }
    }

    // MARK: queries used by the UI

    /// Top groups (or individual processes when `grouped == false`) by a metric.
    func top(_ metric: ProcMetric, grouped: Bool, limit: Int) -> [ProcessGroup] {
        let floor = Self.minVisible(metric)
        var scored: [(group: ProcessGroup, value: Double)] = []
        if grouped {
            scored.reserveCapacity(groups.count)
            for g in groups {
                let v = g.value(metric)
                if v >= floor { scored.append((g, v)) }
            }
        } else {
            for g in groups {
                for m in g.members {
                    let v: Double = switch metric {
                    case .cpu: m.cpu
                    case .memory: Double(m.mem)
                    case .network: m.netIn + m.netOut
                    case .disk: m.diskRead + m.diskWrite
                    }
                    if v >= floor {
                        scored.append((ProcessGroup(id: "\(g.id)#\(m.pid)", name: m.name, appPath: g.appPath, members: [m]), v))
                    }
                }
            }
        }
        scored.sort { $0.value > $1.value }
        return scored.prefix(limit).map(\.group)
    }

    private static func minVisible(_ m: ProcMetric) -> Double {
        switch m {
        case .cpu: 0.05
        case .memory: 1
        case .network: 64          // B/s
        case .disk: 1024           // B/s
        }
    }

    func topOne(_ metric: ProcMetric) -> ProcessGroup? {
        let floor = Self.minVisible(metric)
        var best: ProcessGroup?
        var bestValue = floor
        for g in groups {
            let v = g.value(metric)
            if v >= bestValue {
                if best == nil || v > bestValue {
                    best = g
                    bestValue = v
                }
            }
        }
        return best
    }
}
