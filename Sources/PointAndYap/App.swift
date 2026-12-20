import AppKit
import SwiftUI

@main
struct Main {
    static func main() {
        let args = CommandLine.arguments
        if args.count == 3, args[1] == "--check-audio" { do { try Monitor.check(args[2]) } catch { print(error); exit(1) }; return }
        // The queue from a shell, for agents without the MCP:
        //   PointAndYap --items            open and in-progress items
        //   PointAndYap --done <id>... [--note "what changed"]
        if args.contains("--items") || args.contains("--done") { QueueCLI.run(args); return }
        // Local MCP server for coding agents: PointAndYap --mcp
        if args.contains("--mcp") { MCPServer.run(); return }
        // Headless: PointAndYap --process <session dir>
        if let i = args.firstIndex(of: "--process"), i + 1 < args.count {
            let dir = URL(fileURLWithPath: args[i + 1])
            let done = DispatchSemaphore(value: 0)
            Task.detached {
                let text = await Process.run(dir: dir) { print("pointandyap: \($0)") }
                print(text)
                done.signal()
            }
            done.wait()
            return
        }
        // Offscreen design check: PointAndYap --render-ui <dir>
        if let i = args.firstIndex(of: "--render-ui"), i + 1 < args.count {
            MainActor.assumeIsolated { RenderUI.run(to: URL(fileURLWithPath: args[i + 1])) }
            return
        }
        // Settings of builds before 0.1.1 (bundle id com.marcmaurer.point), carried over once.
        let d = UserDefaults.standard
        if !d.bool(forKey: "migratedSettings"), let old = d.persistentDomain(forName: "com.marcmaurer.point") {
            for (k, v) in old where d.object(forKey: k) == nil { d.set(v, forKey: k) }
        }
        d.set(true, forKey: "migratedSettings")
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy((d.object(forKey: "menuOnly") as? Bool ?? true) ? .accessory : .regular)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let state = AppState()
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var window: NSWindow!
    private func mount() {
        if !(window.contentView is NSHostingView<MainView>) { window.contentView = NSHostingView(rootView: MainView(state: state)) }
    }

    private func releaseMain() {
        window.contentView = nil
        state.sessions = []
    }

    func windowWillClose(_ notification: Notification) {
        releaseMain()
        state.showSettings = false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if state.phase != .idle || state.copying { NSSound.beep(); return .terminateCancel }
        return .terminateNow
    }

    @objc private func showMain() {
        guard state.activeInput == nil else { pill.orderFrontRegardless(); return }
        state.showSettings = false
        state.refreshAccess()
        state.loadSessions()
        mount()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func toggleCapture() {
        state.refreshAccess()
        if state.phase == .idle && !state.allowed { showMain(); return }
        state.toggle()
    }

    @objc private func toggleDock() { state.menuOnly.toggle() }
    @objc private func copyLatest() {
        if let dir = state.latestComplete() { state.copyAll(dir) }
    }
    @objc private func revealFolder() { NSWorkspace.shared.open(Paths.root) }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        func add(_ title: String, _ symbol: String, _ selector: Selector, enabled: Bool = true) {
            let item = menu.addItem(withTitle: title, action: selector, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            item.target = self
            item.isEnabled = enabled
        }
        let idle = state.phase == .idle
        let live = state.activeInput != nil
        add("Open Point and Yap", "macwindow", #selector(showMain))
        add(live ? "Stop recording" : idle ? "Start recording" : "Processing…",
            live ? "stop.circle" : "record.circle", #selector(toggleCapture), enabled: live || idle)
        add(state.copying ? "Copying…" : "Copy all from latest", "doc.on.doc", #selector(copyLatest),
            enabled: idle && !state.copying && state.latestComplete() != nil)
        add("Recordings in Finder", "folder", #selector(revealFolder))
        menu.addItem(.separator())
        add(state.menuOnly ? "Show in Dock" : "Hide from Dock", "dock.rectangle", #selector(toggleDock))
        add("Settings…", "gearshape", #selector(openSettings), enabled: idle)
        menu.addItem(.separator())
        add("Quit Point and Yap", "power", #selector(quitByUser), enabled: idle && !state.copying)
    }

    private func updateIcon(_ live: Bool) {
        status.button?.image = NSImage(systemSymbolName: live ? "record.circle.fill" : "waveform.circle",
                                           accessibilityDescription: "Point and Yap")
        status.button?.contentTintColor = live ? .systemRed : nil
        status.button?.toolTip = live ? "Point and Yap · Recording" : "Point and Yap"
    }
    private var pill: NSPanel!
    private var previousApp: NSRunningApplication?
    private var doubleControl: DoubleControl?

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.mainMenu = makeMenu()
        let tray = NSMenu()
        tray.delegate = self
        status.menu = tray
        updateIcon(false)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 530),
                          styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.backgroundColor = .white
        window.appearance = NSAppearance(named: .aqua)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: MainView(state: state))
        window.center()
        window.setFrameAutosaveName("PointMain")

        pill = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 465, height: 67), styleMask: [.borderless, .nonactivatingPanel],
                       backing: .buffered, defer: false)
        pill.level = .statusBar
        pill.isFloatingPanel = true
        pill.hasShadow = true
        pill.backgroundColor = .clear
        pill.isOpaque = false
        pill.isMovableByWindowBackground = true
        pill.sharingType = .none                  // never in a screenshot
        pill.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        pill.appearance = NSAppearance(named: .aqua)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { if let app, app != .current { self?.previousApp = app } }
        }
        state.ownUI = { [weak self] in self?.pillRect() }
        state.onRecordingChanged = { [weak self] on in self?.recording(on) }
        // Agent configs are only touched after a yes: the first launch asks, later launches follow the switch.
        if AgentInstall.installed {
            if AgentInstall.needsAsking() { state.askAgents = AgentInstall.status().map(\.name) }
            else { DispatchQueue.global(qos: .utility).async { AgentInstall.run() } }
        }
        state.refreshAccess()
        doubleControl = DoubleControl(fire: { [weak self] in if Prefs.doubleControl { self?.toggleCapture() } },
                                      escape: { [weak self] in if Prefs.escCancels { self?.state.cancel() } })
        state.loadSessions()
        Updater.shared.start(state: state)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationDidBecomeActive(_ note: Notification) { state.refreshAccess(); if window?.isVisible == true { state.loadSessions() } }

    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if case .recording = state.phase { return false }
        showMain()
        return true
    }

    private func recording(_ on: Bool) {
        updateIcon(on)
        if on {
            let host = NSHostingView(rootView: PillView(feedback: state.feedback, state: state))
            host.frame = NSRect(x: 0, y: 0, width: 465, height: 67)
            pill.contentView = host
            window.orderOut(nil)
            releaseMain()
            let screen = NSScreen.main ?? NSScreen.screens[0]
            let f = screen.visibleFrame
            pill.setFrameOrigin(NSPoint(x: f.midX - 232, y: f.maxY - 79))
            pill.orderFrontRegardless()
            // Hand the screen back to the app that was in front before Point and Yap.
            previousApp?.activate()
        } else {
            // Discard the animated meter when there is no active recording.
            pill.orderOut(nil)
            pill.contentView = nil
        }
    }

    /// The pill in global top-left coordinates, with a margin.
    private func pillRect() -> CGRect? {
        guard pill.isVisible else { return nil }
        let h = NSScreen.screens.first?.frame.height ?? 0
        let f = pill.frame.insetBy(dx: -12, dy: -12)
        return CGRect(x: f.minX, y: h - f.maxY, width: f.width, height: f.height)
    }

    @objc private func checkForUpdates() { Updater.shared.checkNow() }

    /// ⌘Q and the menu's Quit: the user's choice, so no reopen.
    @objc private func quitByUser() {
        Relaunch.cancel()
        NSApp.terminate(nil)
    }

    @objc private func openSettings() {
        guard state.phase == .idle else { return }
        mount()
        state.loadSessions()
        state.showSettings = true
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makeMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu()
        let updates = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        updates.target = self
        appMenu.addItem(updates)
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Hide Point and Yap", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        appMenu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Point and Yap", action: #selector(quitByUser), keyEquivalent: "q")
        quit.target = self
        appMenu.addItem(quit)
        appItem.submenu = appMenu
        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        edit.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = edit
        let winItem = NSMenuItem(); main.addItem(winItem)
        let win = NSMenu(title: "Window")
        win.addItem(NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        win.addItem(NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        winItem.submenu = win
        return main
    }
}
