import AppKit
import SwiftUI

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let simulate: Bool
    let store: Store
    let home = HomeDetector()
    private(set) var engine: Engine!
    private var activity: NSObjectProtocol?

    private var statusItem: NSStatusItem!
    private var overlays: [NSWindow] = []
    private var headsUpPanel: NSPanel?
    private var headsUpText: String?
    private var windows: [String: NSWindow] = [:]
    private var timer: Timer?
    private var lockFD: Int32 = -1

    init(simulate: Bool) {
        self.simulate = simulate
        self.store = Store(simulate: simulate)
        super.init()
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        // Lock first: a second copy must not touch state.json at all.
        guard acquireSingleInstanceLock() else {
            // Already running: ask that copy to show its control window, then leave.
            DistributedNotificationCenter.default().postNotificationName(
                Self.showNote, object: simulate ? "sim" : "real", userInfo: nil, deliverImmediately: true)
            exit(0)
        }
        DistributedNotificationCenter.default().addObserver(forName: Self.showNote, object: simulate ? "sim" : "real",
                                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.openControlPanel() }
        }
        engine = Engine(store: store, home: home, simulate: simulate)
        // Keep the 1 s timer honest; App Nap throttling would look like a long break.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep], reason: "Offhours session timing")
        installEditMenu()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        engine.onScreenChange = { [weak self] s in self?.showOverlay(s) }
        engine.onSleepDisplay = { [weak self] in self?.sleepDisplay() }

        observeSystem()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer!, forMode: .common)

        if engine.needsSetup { openSetup() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.writeDiagnostics() }
        tick()

        // Testing aid: --quit-after N exits on its own (only together with --simulate).
        if simulate, let i = CommandLine.arguments.firstIndex(of: "--quit-after"),
           i + 1 < CommandLine.arguments.count, let n = Double(CommandLine.arguments[i + 1]) {
            DispatchQueue.main.asyncAfter(deadline: .now() + n) { [weak self] in self?.quit() }
        }
    }

    // MARK: loop

    private func tick() {
        engine.tick()
        updateStatusTitle()
        updateHeadsUp()
        enforceOverlay()
    }

    private func updateStatusTitle() {
        guard let b = statusItem.button else { return }
        let prefix = simulate ? "SIM " : ""
        if let r = engine.remaining, engine.state.session != nil {
            b.title = "\(prefix)\(Engine.fmt(r))"
            b.image = NSImage(systemSymbolName: "hourglass", accessibilityDescription: "Offhours")
        } else {
            b.title = prefix.trimmingCharacters(in: .whitespaces)
            b.image = NSImage(systemSymbolName: engine.isPaused ? "pause.circle" : "moon.zzz", accessibilityDescription: "Offhours")
        }
        b.imagePosition = .imageLeading
    }

    // MARK: overlay

    private func showOverlay(_ s: Engine.Screen) {
        overlays.forEach { $0.orderOut(nil) }
        overlays = []
        guard s != .none else {
            NSApp.presentationOptions = []
            return
        }
        let screens = NSScreen.screens
        for (i, scr) in screens.enumerated() {
            let w = OverlayWindow(contentRect: scr.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.setFrame(scr.frame, display: true)
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.isReleasedWhenClosed = false
            let root: AnyView
            if i == 0 {
                root = s == .gate ? AnyView(GateView(engine: engine)) : AnyView(CheckInView(engine: engine))
            } else {
                root = AnyView(SecondaryScreenView())
            }
            w.contentView = NSHostingView(rootView: root)
            overlays.append(w)
        }
        NSApp.activate()
        overlays.first?.makeKeyAndOrderFront(nil)
        overlays.dropFirst().forEach { $0.orderFrontRegardless() }
        applyKioskOptions()
    }

    private func applyKioskOptions() {
        // Valid combination per AppKit rules: hiding the menu bar requires hiding the Dock,
        // disabling process switching requires the Dock hidden.
        NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching,
                                     .disableHideApplication, .disableAppleMenu]
    }

    /// Keep the overlay on top and focused if something else grabs focus.
    private func enforceOverlay() {
        guard !overlays.isEmpty else { return }
        if !NSApp.isActive {
            NSApp.activate()
        }
        if NSApp.isActive && NSApp.presentationOptions.isEmpty { applyKioskOptions() }
        overlays.forEach { $0.orderFrontRegardless() }
        if let main = overlays.first, !main.isKeyWindow { main.makeKey() }
    }

    // MARK: heads-up banner

    private func updateHeadsUp() {
        let text = overlays.isEmpty ? engine.headsUp : nil
        guard text != headsUpText else { return }
        headsUpText = text
        headsUpPanel?.orderOut(nil)
        headsUpPanel = nil
        guard let text, let scr = NSScreen.screens.first else { return }
        let size = NSSize(width: 380, height: 58)
        let vf = scr.visibleFrame
        let p = NSPanel(contentRect: NSRect(x: vf.maxX - size.width - 16, y: vf.maxY - size.height - 12,
                                            width: size.width, height: size.height),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.contentView = NSHostingView(rootView: HeadsUpView(text: text))
        p.orderFrontRegardless()
        headsUpPanel = p
    }

    // MARK: system events

    private func observeSystem() {
        let ws = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                  NSWorkspace.sessionDidResignActiveNotification] {
            ws.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.engine.awayBegan() }
            }
        }
        for n in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                  NSWorkspace.sessionDidBecomeActiveNotification] {
            ws.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.engine.awayEnded(); self?.tick() }
            }
        }
        let dn = DistributedNotificationCenter.default()
        dn.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.engine.awayBegan() }
        }
        dn.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.engine.awayEnded(); self?.tick() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.overlays.isEmpty else { return }
                let screens = NSScreen.screens
                if screens.count == self.overlays.count {
                    for (w, scr) in zip(self.overlays, screens) { w.setFrame(scr.frame, display: true) }
                } else {
                    self.showOverlay(self.engine.screen)   // draft text lives in Engine, so nothing is lost
                }
            }
        }
    }

    private func sleepDisplay() {
        guard !simulate else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            p.arguments = ["displaysleepnow"]
            try? p.run()
        }
    }

    // MARK: menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(disabled(statusLine()))
        if let s = engine.state.session {
            menu.addItem(disabled("“\(s.task)”"))
            menu.addItem(item("Done for now · sleep laptop", #selector(doneNow)))
        }
        menu.addItem(.separator())
        menu.addItem(item("This week…", #selector(openSummary)))
        let pause = NSMenuItem(title: "Pause Offhours", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for m in [30, 60, 120] where m <= engine.config.pauseMaxMinutes {
            let i = item(m < 60 ? "For \(m) minutes…" : "For \(m / 60) hour\(m > 60 ? "s" : "")…", #selector(pauseChosen(_:)))
            i.tag = m
            sub.addItem(i)
        }
        pause.submenu = sub
        menu.addItem(pause)
        menu.addItem(item("Settings…", #selector(openSettingsGate)))
        menu.addItem(item("Open data folder", #selector(openDataFolder)))
        if simulate {
            menu.addItem(.separator())
            menu.addItem(disabled("Simulation (1 min = 6 s)"))
            let h = item("At home", #selector(simToggleHome)); h.state = engine.simHome ? .on : .off; menu.addItem(h)
            let o = item("Outside work hours", #selector(simToggleOff)); o.state = engine.simOffHours ? .on : .off; menu.addItem(o)
            menu.addItem(item("Pretend laptop was closed for a while", #selector(simBreak)))
            menu.addItem(item("Quit simulation", #selector(quit)))
        }
    }

    private func statusLine() -> String {
        if engine.needsSetup { return "Not set up yet" }
        if engine.isPaused, let u = engine.state.pausedUntil { return "Paused until \(Self.time(u))" }
        if engine.isWorkTime { return "Work hours · no prompts" }
        if !engine.isHome { return "Not at home · no prompts" }
        if let r = engine.remaining, engine.state.session != nil { return "\(Engine.fmt(r)) left" }
        return "Off hours at home"
    }

    private static func time(_ d: Date) -> String { let f = DateFormatter(); f.dateFormat = "h:mm a"; return f.string(from: d) }

    private func item(_ t: String, _ sel: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: t, action: sel, keyEquivalent: ""); i.target = self; return i
    }
    private func disabled(_ t: String) -> NSMenuItem {
        let i = NSMenuItem(title: t, action: nil, keyEquivalent: ""); i.isEnabled = false; return i
    }

    @objc func doneNow() { engine.done() }
    @objc private func openDataFolder() { NSWorkspace.shared.open(store.dir) }
    @objc private func simToggleHome() { engine.simHome.toggle(); tick() }
    @objc private func simToggleOff() { engine.simOffHours.toggle(); tick() }
    @objc private func simBreak() { engine.simulateLongBreak(); tick() }
    @objc private func quit() { engine.state.overlayVisible = false; engine.persist(); NSApp.terminate(nil) }

    @objc func openSummary() {
        present("summary", title: "Offhours · This week", SummaryView(records: store.readLog()))
    }

    @objc func pauseChosen(_ sender: NSMenuItem) {
        let m = sender.tag
        present("friction", title: "Pause Offhours", FrictionView(
            title: "Pause for \(m) minutes?",
            explanation: "No prompts or check-ins until the pause ends. It's logged and shows up in your weekly summary.",
            phrase: "I am choosing to turn off my guardrails",
            seconds: Int(engine.secs(Double(engine.config.pauseFrictionSeconds))),
            onPass: { [weak self] reason in self?.engine.pause(minutes: m, reason: reason); self?.close("friction") },
            onCancel: { [weak self] in self?.close("friction") }))
    }

    @objc func openSettingsGate() {
        present("friction", title: "Change rules", FrictionView(
            title: "Change your rules?",
            explanation: "You set these rules when you were thinking clearly. Wait it out, then say why.",
            phrase: "I am changing my rules on purpose",
            seconds: Int(engine.secs(Double(engine.config.settingsFrictionSeconds))),
            onPass: { [weak self] reason in
                guard let self else { return }
                self.close("friction")
                self.present("settings", title: "Offhours Settings",
                             SettingsView(engine: self.engine, reason: reason, onClose: { [weak self] in self?.close("settings") }))
            },
            onCancel: { [weak self] in self?.close("friction") }))
    }

    private func openSetup() {
        present("setup", title: "Offhours Setup", SetupView(engine: engine, onDone: { [weak self] in self?.close("setup") }))
    }

    // MARK: windows

    private func present<V: View>(_ key: String, title: String, _ view: V) {
        close(key)
        let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = title
        w.contentView = NSHostingView(rootView: view)
        w.isReleasedWhenClosed = false
        w.level = .floating
        w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        w.center()
        windows[key] = w
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
        w.orderFrontRegardless()
    }

    private func close(_ key: String) {
        windows[key]?.close()
        windows[key] = nil
    }

    static let showNote = Notification.Name("local.offhours.show")

    /// Opening the app again (Spotlight, Finder, `open`) shows this, in case the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openControlPanel()
        return false
    }

    func openControlPanel() {
        if engine.needsSetup { openSetup(); return }
        present("panel", title: "Offhours", ControlPanelView(
            status: statusLine(),
            task: engine.state.session?.task,
            onDone: { [weak self] in self?.close("panel"); self?.doneNow() },
            onWeek: { [weak self] in self?.close("panel"); self?.openSummary() },
            onPause: { [weak self] m in
                self?.close("panel")
                let i = NSMenuItem(); i.tag = m; self?.pauseChosen(i)
            },
            onSettings: { [weak self] in self?.close("panel"); self?.openSettingsGate() }))
    }

    private func writeDiagnostics() {
        var lines = ["at: \(Date())"]
        if let w = statusItem.button?.window {
            lines.append("statusItem frame: \(w.frame) visible: \(w.isVisible) occlusionVisible: \(w.occlusionState.contains(.visible))")
        } else {
            lines.append("statusItem: no window")
        }
        lines.append("statusItem.isVisible: \(statusItem.isVisible)")
        lines.append("screens: \(NSScreen.screens.map { "\($0.frame) safeTop=\($0.safeAreaInsets.top) auxL=\(String(describing: $0.auxiliaryTopLeftArea)) auxR=\(String(describing: $0.auxiliaryTopRightArea))" })")
        for (k, w) in windows { lines.append("window \(k): frame \(w.frame) visible \(w.isVisible) onActiveSpace \(w.isOnActiveSpace)") }
        try? lines.joined(separator: "\n").write(to: store.dir.appendingPathComponent("diagnostics.txt"), atomically: true, encoding: .utf8)
    }

    private func installEditMenu() {
        // No Quit item on purpose. Edit menu so Cmd-C / Cmd-V work in text fields.
        let main = NSMenu()
        let appItem = NSMenuItem(); appItem.submenu = NSMenu(); main.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    private func acquireSingleInstanceLock() -> Bool {
        let path = store.dir.appendingPathComponent("instance.lock").path
        lockFD = open(path, O_CREAT | O_RDWR, 0o644)
        return lockFD >= 0 && flock(lockFD, LOCK_EX | LOCK_NB) == 0
    }
}
