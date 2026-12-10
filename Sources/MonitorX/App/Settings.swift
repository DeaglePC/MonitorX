import Foundation
import Observation
import ServiceManagement

enum MenuBarAppearance: String {
    case automatic, compact, detailed
}

enum MenuBarClickBehavior: String { case quickPanel, mainWindow }

enum QuotaDisplayMode: String {
    case remaining, used

    func percent(fromRemaining remaining: Double) -> Double {
        let clamped = max(0, min(100, remaining))
        return self == .remaining ? clamped : max(0, min(100, 100 - clamped))
    }

    func label(fromRemaining remaining: Double?) -> String {
        let formatted = remaining.map { Fmt.percent(percent(fromRemaining: $0) / 100) } ?? "—"
        return self == .remaining ? L("Remaining: %@", formatted) : L("Used: %@", formatted)
    }
}

@Observable
final class Settings {
    var menuBarClickBehavior: MenuBarClickBehavior {
        didSet { UserDefaults.standard.set(menuBarClickBehavior.rawValue, forKey: "menuBarClickBehavior") }
    }
    var showClaudeUsage: Bool { didSet { save("showClaudeUsage", showClaudeUsage) } }
    var showClaudeInMenuBar: Bool { didSet { save("showClaudeInMenuBar", showClaudeInMenuBar) } }
    var showCodexInMenuBar: Bool { didSet { save("showCodexInMenuBar", showCodexInMenuBar) } }
    var showCodexUsage: Bool { didSet { save("showCodexUsage", showCodexUsage) } }
    var showAntigravityUsage: Bool { didSet { save("showAntigravityUsage", showAntigravityUsage) } }
    var showAntigravityInMenuBar: Bool { didSet { save("showAntigravityInMenuBar", showAntigravityInMenuBar) } }
    var showAgentTokens: Bool { didSet { save("showAgentTokens", showAgentTokens) } }
    var quotaDisplayMode: QuotaDisplayMode {
        didSet { UserDefaults.standard.set(quotaDisplayMode.rawValue, forKey: "quotaDisplayMode") }
    }
    var menuBarAppearance: MenuBarAppearance {
        didSet { UserDefaults.standard.set(menuBarAppearance.rawValue, forKey: "menuBarAppearance") }
    }
    var showCPU: Bool { didSet { save("showCPU", showCPU) } }
    var showMemory: Bool { didSet { save("showMemory", showMemory) } }
    var showNetwork: Bool { didSet { save("showNetwork", showNetwork) } }
    var showDisk: Bool { didSet { save("showDisk", showDisk) } }
    var showTemperature: Bool { didSet { save("showTemperature", showTemperature) } }
    var showFan: Bool { didSet { save("showFan", showFan) } }
    var groupByApp: Bool { didSet { save("groupByApp", groupByApp) } }

    var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled

    init() {
        let d = UserDefaults.standard
        menuBarClickBehavior = MenuBarClickBehavior(rawValue: d.string(forKey: "menuBarClickBehavior") ?? "") ?? .quickPanel
        d.register(defaults: ["showClaudeUsage": true, "showClaudeInMenuBar": true])
        showClaudeUsage = d.bool(forKey: "showClaudeUsage")
        showClaudeInMenuBar = d.bool(forKey: "showClaudeInMenuBar")
        d.register(defaults: ["showCodexUsage": true, "showCodexInMenuBar": true])
        showCodexInMenuBar = d.bool(forKey: "showCodexInMenuBar")
        showCodexUsage = d.bool(forKey: "showCodexUsage")
        d.register(defaults: ["showAntigravityUsage": true, "showAntigravityInMenuBar": true, "showAgentTokens": true])
        showAntigravityUsage = d.bool(forKey: "showAntigravityUsage")
        showAntigravityInMenuBar = d.bool(forKey: "showAntigravityInMenuBar")
        showAgentTokens = d.bool(forKey: "showAgentTokens")
        quotaDisplayMode = QuotaDisplayMode(rawValue: d.string(forKey: "quotaDisplayMode") ?? "") ?? .remaining
        menuBarAppearance = MenuBarAppearance(rawValue: d.string(forKey: "menuBarAppearance") ?? "") ?? .automatic
        d.register(defaults: ["showCPU": true, "showMemory": true, "showNetwork": true, "showDisk": false,
                               "showTemperature": false, "showFan": false, "groupByApp": true])
        showCPU = d.bool(forKey: "showCPU")
        showMemory = d.bool(forKey: "showMemory")
        showNetwork = d.bool(forKey: "showNetwork")
        showDisk = d.bool(forKey: "showDisk")
        showTemperature = d.bool(forKey: "showTemperature")
        showFan = d.bool(forKey: "showFan")
        groupByApp = d.bool(forKey: "groupByApp")
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("MonitorX: launch-at-login failed: \(error.localizedDescription)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func save(_ key: String, _ value: Bool) {
        UserDefaults.standard.set(value, forKey: key)
    }
}
