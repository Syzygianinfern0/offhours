import AppKit
import SwiftUI

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// The heads-up banner: drag it anywhere; near a screen edge it sticks to that edge.
/// It never takes focus from what you're doing.
final class DraggablePanel: NSPanel {
    private var grab: NSPoint?
    override var canBecomeKey: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            grab = NSEvent.mouseLocation.applying(.init(translationX: -frame.origin.x, y: -frame.origin.y))
            NSCursor.closedHand.push()
        case .leftMouseDragged:
            if let g = grab {
                let m = NSEvent.mouseLocation
                setFrameOrigin(NSPoint(x: m.x - g.x, y: m.y - g.y))
            }
        case .leftMouseUp:
            if grab != nil { NSCursor.pop() }
            grab = nil
            snapToEdges(animated: true)
        default:
            super.sendEvent(event)
        }
    }

    /// Near an edge (within `reach`), it sticks to that edge. Dropped further in, it stays where you left it.
    func snapToEdges(animated: Bool) {
        let center = NSPoint(x: frame.midX, y: frame.midY)
        guard let scr = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? NSScreen.main else { return }
        let vf = scr.visibleFrame
        let reach: CGFloat = 80, mx: CGFloat = 16, my: CGFloat = 12
        var o = frame.origin
        // Keep it on screen first.
        o.x = min(max(o.x, vf.minX + mx), vf.maxX - frame.width - mx)
        o.y = min(max(o.y, vf.minY + my), vf.maxY - frame.height - my)
        if o.x - vf.minX < reach { o.x = vf.minX + mx }
        else if vf.maxX - (o.x + frame.width) < reach { o.x = vf.maxX - frame.width - mx }
        if o.y - vf.minY < reach { o.y = vf.minY + my }
        else if vf.maxY - (o.y + frame.height) < reach { o.y = vf.maxY - frame.height - my }
        guard o != frame.origin else { return }
        setFrame(NSRect(origin: o, size: frame.size), display: true, animate: animated)
    }

    /// Top-right of the main display: where the banner always starts.
    static func defaultOrigin(size: NSSize) -> NSPoint {
        let vf = (NSScreen.screens.first ?? NSScreen.main)?.visibleFrame ?? .zero
        return NSPoint(x: vf.maxX - size.width - 16, y: vf.maxY - size.height - 12)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let simulate: Bool
    let store: Store
    let home = HomeDetector()
    private(set) var engine: Engine!
    private var activity: NSObjectProtocol?
    private let keepAwake = KeepAwake()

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
        engine.onKeepAwake = { [weak self] on in
            guard let self, !self.simulate else { return }
            self.keepAwake.set(on)
        }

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
        watchForLook()
        updateStatusTitle()
        updateHeadsUp()
        enforceOverlay()
    }

    private func updateStatusTitle() {
        guard let b = statusItem.button else { return }
        let prefix = simulate ? "SIM " : ""
        if let h = engine.state.handoff {
            b.title = "\(prefix)\(Engine.fmt(h.remaining))"
            b.image = NSImage(systemSymbolName: "figure.walk", accessibilityDescription: "Offhours: handed off")
        } else if let r = engine.remaining, engine.state.session != nil {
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
        promptShownAt = s == .none ? nil : Date()
        guard s != .none else {
            NSApp.presentationOptions = []
            updateHeadsUp()   // a wrap-up's banner shows right away, not at the next tick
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
                switch s {
                case .gate: root = AnyView(GateView(engine: engine))
                case .handoff: root = AnyView(HandoffView(engine: engine))
                default: root = AnyView(CheckInView(engine: engine))
                }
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

    // MARK: noticing that you're looking

    private var promptShownAt: Date?
    /// When the screen last became awake and unlocked.
    private var screenInUseSince: Date?

    /// A prompt's countdowns start only once you're actually at it: the display is awake, the
    /// screen is unlocked, and you've touched the keyboard or trackpad since the prompt appeared.
    /// Waking the laptop puts the prompt up behind the lock screen, so without this its timer
    /// would already be running while you unlock.
    private func watchForLook() {
        let t = Date()
        guard Self.screenInUse else { screenInUseSince = nil; return }
        if screenInUseSince == nil { screenInUseSince = t }
        guard !overlays.isEmpty, !engine.promptSeen, let shown = promptShownAt, let inUse = screenInUseSince else { return }
        let idle = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!)
        if t.addingTimeInterval(-idle) > max(shown, inUse) { engine.markPromptSeen() }
    }

    private static var screenInUse: Bool {
        if CGDisplayIsAsleep(CGMainDisplayID()) != 0 { return false }
        let d = CGSessionCopyCurrentDictionary() as? [String: Any]
        if (d?["CGSSessionScreenIsLocked"] as? Bool) == true { return false }
        if (d?[kCGSessionOnConsoleKey as String] as? Bool) == false { return false }
        return true
    }

    // MARK: heads-up banner

    private let headsUpSize = NSSize(width: 380, height: 58)

    private func updateHeadsUp() {
        let text = overlays.isEmpty ? engine.headsUp : nil
        guard text != headsUpText else { return }
        headsUpText = text
        guard let text else {
            headsUpPanel?.orderOut(nil)
            headsUpPanel = nil
            return
        }
        // Reuse the panel while it's up, so a drag isn't undone when the countdown text changes.
        if let p = headsUpPanel, let host = p.contentView as? NSHostingView<HeadsUpView> {
            host.rootView = HeadsUpView(text: text)
            return
        }
        let p = DraggablePanel(contentRect: NSRect(origin: DraggablePanel.defaultOrigin(size: headsUpSize), size: headsUpSize),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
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
            if engine.canHandOff {
                menu.addItem(item("Hand off to my agent · pause my timer", #selector(handOff)))
            }
            menu.addItem(item("Done for now · sleep laptop", #selector(doneNow)))
        }
        if let h = engine.state.handoff {
            menu.addItem(disabled("“\(h.task)”"))
            menu.addItem(item("Pick up where I left off", #selector(resumeHandoff)))
            menu.addItem(item("Done for tonight · sleep laptop", #selector(doneNow)))
        }
        if engine.wantsGray {
            menu.addItem(item("Bring back color", #selector(bringBackColor)))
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
        if engine.wfhAvailable {
            menu.addItem(item("Staying home today…", #selector(openWFHGate)))
        }
        menu.addItem(item("Settings…", #selector(openSettingsGate)))
        menu.addItem(item("Open data folder", #selector(openDataFolder)))
        if simulate {
            menu.addItem(.separator())
            menu.addItem(disabled("Simulation (1 min = 6 s)"))
            let h = item("At home", #selector(simToggleHome)); h.state = engine.simHome ? .on : .off; menu.addItem(h)
            let o = item("Outside work hours", #selector(simToggleOff)); o.state = engine.simOffHours ? .on : .off; menu.addItem(o)
            let mo = item("Workday morning, haven't left home", #selector(simToggleMorning)); mo.state = engine.simMorning ? .on : .off; menu.addItem(mo)
            menu.addItem(item("Pretend laptop was closed for a while", #selector(simBreak)))
            menu.addItem(item("Quit simulation", #selector(quit)))
        }
    }

    private func statusLine() -> String {
        if engine.needsSetup { return "Not set up yet" }
        if engine.isPaused, let u = engine.state.pausedUntil { return "Paused until \(Self.time(u))" }
        if engine.meetingActive, engine.isHome, let u = engine.state.meetingUntil { return "Meeting · no prompts until \(Self.time(u))" }
        if engine.workExempt {
            if engine.wfhToday && engine.isHome { return "Working from home · no prompts" }
            return "Work hours · no prompts"
        }
        if !engine.isHome { return "Not at home · no prompts" }
        if let h = engine.state.handoff { return "Handed off · \(Engine.fmt(h.remaining)) left" }
        if let r = engine.remaining, engine.state.session != nil { return "\(Engine.fmt(r)) left" }
        if engine.morningActive { return "Morning · \(engine.config.morningCapMinutes) min at a time until you leave" }
        if engine.isWorkTime { return "Work hours at home · guarded" }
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
    @objc func handOff() { engine.handOff() }
    @objc func resumeHandoff() { engine.resumeHandoff() }
    @objc func bringBackColor() { engine.bringBackColor() }
    @objc private func openDataFolder() { NSWorkspace.shared.open(store.dir) }
    @objc private func simToggleHome() { engine.simHome.toggle(); tick() }
    @objc private func simToggleOff() { engine.simOffHours.toggle(); tick() }
    @objc private func simToggleMorning() { engine.simMorning.toggle(); if engine.simMorning { engine.state.leftHomeAt = nil }; tick() }
    @objc private func simBreak() { engine.simulateLongBreak(); tick() }
    @objc private func quit() { engine.state.overlayVisible = false; engine.persist(); NSApp.terminate(nil) }

    private let nav = PanelNav()

    @objc func openSummary() { openPanel(.week) }

    @objc func pauseChosen(_ sender: NSMenuItem) { openPanel(.pauseGate(minutes: sender.tag)) }

    @objc func openSettingsGate() { openPanel(.settingsGate) }

    @objc func openWFHGate() { openPanel(.wfhGate) }

    func openPanel(_ page: PanelPage) {
        if engine.needsSetup { openSetup(); return }
        nav.page = page
        if let w = windows["panel"] {
            NSApp.activate(); w.makeKeyAndOrderFront(nil); w.orderFrontRegardless()
            return
        }
        present("panel", title: "Offhours", ControlWindowView(
            engine: engine, nav: nav, store: store,
            status: { [weak self] in self?.statusLine() ?? "" },
            onDone: { [weak self] in self?.doneNow() }))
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

    func openControlPanel() { openPanel(.home) }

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
