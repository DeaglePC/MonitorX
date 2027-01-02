import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let monitor = SystemMonitor()
    private let settings = Settings()
    private var panel: PanelController!
    private var statusItem: StatusItemController!
    private var mainWindow: MainWindowController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = PanelController(monitor: monitor, settings: settings)
        mainWindow = MainWindowController(monitor: monitor, settings: settings, panel: panel)
        statusItem = StatusItemController(monitor: monitor, settings: settings, panel: panel, mainWindow: mainWindow)
        monitor.start()

        let menu = NSMenu()
        let applicationItem = NSMenuItem()
        let applicationMenu = NSMenu(title: "MonitorX")
        applicationMenu.addItem(withTitle: "", action: #selector(openWindow), keyEquivalent: "0").target = self
        #if !APPSTORE
        applicationMenu.addItem(withTitle: "", action: #selector(checkForUpdates), keyEquivalent: "").target = self
        #endif
        applicationMenu.addItem(.separator())
        applicationMenu.addItem(withTitle: "", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        applicationMenu.delegate = self
        menuNeedsUpdate(applicationMenu)
        applicationItem.submenu = applicationMenu
        menu.addItem(applicationItem)
        NSApp.mainMenu = menu

        DispatchQueue.main.async { [weak self] in
            self?.mainWindow.show()
        }
    }

    // The application menu outlives in-app language changes.
    func menuNeedsUpdate(_ menu: NSMenu) {
        for item in menu.items {
            switch item.action {
            case #selector(openWindow): item.title = L("Open MonitorX")
            #if !APPSTORE
            case #selector(checkForUpdates): item.title = L("Check for Updates…")
            #endif
            case #selector(NSApplication.terminate(_:)): item.title = L("Quit MonitorX")
            default: break
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        mainWindow?.show()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc private func openWindow() { mainWindow.show() }

    #if !APPSTORE
    @objc func checkForUpdates() { mainWindow.showUpdates() }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        DownloadedUpdate.isInstalling ? .terminateCancel : .terminateNow
    }
    #endif

    func applicationWillTerminate(_ notification: Notification) {
        monitor.shutdown()
    }
}
