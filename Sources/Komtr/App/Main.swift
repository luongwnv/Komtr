import AppKit
import SwiftUI

@main
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }

    private var window: ChromeWindow!
    private var statusBar: StatusBarController?

    private var launchedAsLoginItem = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        if let event = NSAppleEventManager.shared().currentAppleEvent,
           event.eventClass == AEEventClass(kCoreEventClass),
           event.eventID == AEEventID(kAEOpenApplication),
           event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem) {
            launchedAsLoginItem = true
        }
        if !launchedAsLoginItem, AppSettings.shared.openAtLogin, let session = Self.sessionStart(),
           Date().timeIntervalSince(session) < 120 {
            launchedAsLoginItem = true
        }
    }

    private static func sessionStart() -> Date? {
        let me = getuid()
        for kp in ProcessSampler.allKinfo() where kp.kp_eproc.e_ucred.cr_uid == me {
            var comm = kp.kp_proc.p_comm
            let name = withUnsafeBytes(of: &comm) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            if name == "loginwindow" {
                let t = kp.kp_proc.p_starttime
                return Date(timeIntervalSince1970: TimeInterval(t.tv_sec) + TimeInterval(t.tv_usec) / 1e6)
            }
        }
        return nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let settings = AppSettings.shared
        settings.applyAppearance()
        Monitor.shared.start(interval: settings.interval)

        let launchedHidden = launchedAsLoginItem || ProcessInfo.processInfo.arguments.contains("--background")
        NSApp.setActivationPolicy(.regular)
        buildMenu()

        let actions = WindowActions(
            close: { [weak self] in self?.window.close() },
            minimize: { [weak self] in self?.window.miniaturize(nil) },
            zoom: { [weak self] full in
                if full { self?.window.toggleFullScreen(nil) } else { self?.window.toggleZoom() }
            })
        window = ChromeWindow(root: RootView(actions: actions))
        window.delegate = self

        statusBar = StatusBarController(openWindow: { [weak self] page in self?.showWindow(page: page) })
        settings.onMenuBarChange = { [weak self] in self?.statusBar?.rebuild() }
        settings.onLanguageChange = { [weak self] in
            self?.buildMenu()
            self?.statusBar?.rebuild()
        }

        if let dir = Sys.snapshotDir {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            Snapshots.run(window: window, into: dir)
            return
        }
        if !launchedHidden {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        } else if settings.hideDockIconWhenClosed && !settings.menuBarMeasures.isEmpty {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func showWindow(page: Page? = nil) {
        if let page { Router.shared.page = page }
        NSApp.setActivationPolicy(.regular)
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        AppSettings.shared.menuBarMeasures.isEmpty
    }

    func windowWillClose(_ notification: Notification) {
        let s = AppSettings.shared
        if s.hideDockIconWhenClosed && !s.menuBarMeasures.isEmpty {
            DispatchQueue.main.async { NSApp.setActivationPolicy(.accessory) }
        }
    }

    @objc private func openSettings() { showWindow(page: .settings) }
    @objc private func openAbout() { showWindow(page: .about) }
    @objc private func toggleSidebar() { AppSettings.shared.sidebarVisible.toggle() }
    @objc private func closeWindow() { window.close() }
    @objc private func minimizeWindow() { window.miniaturize(nil) }
    @objc private func zoomWindow() { window.toggleZoom() }
    @objc private func fullScreen() { window.toggleFullScreen(nil) }
    @objc private func togglePause() { Monitor.shared.paused.toggle() }
    @objc private func goPage(_ sender: NSMenuItem) {
        if let p = Page(rawValue: sender.representedObject as? String ?? "") { showWindow(page: p) }
    }

    private func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: tr("About Komtr"), action: #selector(openAbout), keyEquivalent: "").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: tr("Settings…"), action: #selector(openSettings), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: tr("Hide Komtr"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: tr("Hide Others"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: tr("Show All"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: tr("Quit Komtr"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: tr("Edit"))
        edit.addItem(withTitle: tr("Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: tr("Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: tr("Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: tr("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: tr("Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: tr("Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let viewItem = NSMenuItem()
        let view = NSMenu(title: tr("View"))
        for (i, page) in Page.allCases.enumerated() {
            let item = NSMenuItem(title: page.title, action: #selector(goPage(_:)), keyEquivalent: i < 9 ? "\(i + 1)" : "")
            item.representedObject = page.rawValue
            item.target = self
            view.addItem(item)
        }
        view.addItem(.separator())
        let sidebar = view.addItem(withTitle: tr("Toggle Sidebar"), action: #selector(toggleSidebar), keyEquivalent: "s")
        sidebar.keyEquivalentModifierMask = [.command, .control]
        sidebar.target = self
        view.addItem(withTitle: tr("Pause or Resume Updates"), action: #selector(togglePause), keyEquivalent: "p").target = self
        let fs = view.addItem(withTitle: tr("Toggle Full Screen"), action: #selector(fullScreen), keyEquivalent: "f")
        fs.keyEquivalentModifierMask = [.command, .control]
        fs.target = self
        viewItem.submenu = view
        main.addItem(viewItem)

        let winItem = NSMenuItem()
        let win = NSMenu(title: tr("Window"))
        win.addItem(withTitle: tr("Minimize"), action: #selector(minimizeWindow), keyEquivalent: "m").target = self
        win.addItem(withTitle: tr("Zoom"), action: #selector(zoomWindow), keyEquivalent: "").target = self
        win.addItem(withTitle: tr("Close Window"), action: #selector(closeWindow), keyEquivalent: "w").target = self
        win.addItem(.separator())
        win.addItem(withTitle: tr("Bring All to Front"), action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        winItem.submenu = win
        main.addItem(winItem)
        NSApp.windowsMenu = win
        NSApp.mainMenu = main
    }
}
