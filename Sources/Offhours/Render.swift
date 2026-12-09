import AppKit
import SwiftUI

/// Developer aid: `Offhours --render <dir>` draws each screen offscreen to PNG files and exits.
@MainActor
enum Renderer {
    static func run(to dir: String) {
        let store = Store(simulate: true)
        let engine = Engine(store: store, home: HomeDetector(), simulate: true)
        engine.state = PersistedState()
        engine.tick()

        save(GateView(engine: engine), "gate", dir, size: NSSize(width: 1280, height: 800))

        engine.state.chain = 2
        engine.state.sittingStart = engine.now.addingTimeInterval(-6 * 7)
        engine.state.lastTask = "Order groceries for the week, then reply to the email about the lease renewal"
        engine.draftTask = "Finish the grocery order and a much longer description that keeps going past the edge"
        engine.state.gateCooldownEnd = engine.now.addingTimeInterval(12)
        save(GateView(engine: engine), "cooldown", dir, size: NSSize(width: 1280, height: 800))

        engine.state.gateCooldownEnd = engine.now.addingTimeInterval(-1)
        engine.state.gateReadyAt = engine.now.addingTimeInterval(-1)
        save(GateView(engine: engine), "gate-extension", dir, size: NSSize(width: 1280, height: 800))

        engine.state.chain = 1
        save(CheckInView(engine: engine), "checkin", dir, size: NSSize(width: 1280, height: 800))
        save(CheckInView(engine: engine, confirming: true), "checkin-confirm", dir, size: NSSize(width: 1280, height: 800))
        save(HeadsUpView(text: "2m left · Book flights for the conference"), "headsup", dir, size: NSSize(width: 380, height: 58))
        save(FrictionView(title: "Change your rules?", explanation: "You set these rules when you were thinking clearly. Wait it out, then say why.",
                          phrase: "I am changing my rules on purpose", seconds: 60, onPass: { _ in }, onCancel: {}),
             "friction", dir, size: nil)
        renderHandoff(engine, dir)
        let now = Date()
        let demo: [LogRecord] = [
            LogRecord(type: "session", at: now, task: "Book flights for the conference", kind: "normal", start: now.addingTimeInterval(-7200), end: now.addingTimeInterval(-5400), plannedMinutes: 30, chainIndex: 0, endedBy: "timeUp"),
            LogRecord(type: "session", at: now, task: "Book flights for the conference", kind: "normal", start: now.addingTimeInterval(-5400), end: now.addingTimeInterval(-4500), plannedMinutes: 15, chainIndex: 1, endedBy: "done"),
            LogRecord(type: "session", at: now, task: "Order groceries", kind: "normal", start: now.addingTimeInterval(-3000), end: now.addingTimeInterval(-2400), plannedMinutes: 15, chainIndex: 0, endedBy: "putAway"),
            LogRecord(type: "event", at: now, event: "urgent", note: "lease renewal deadline"),
        ]
        save(SummaryView(records: demo), "summary", dir, size: nil)
        save(SettingsView(engine: engine, reason: "", onClose: {}), "settings", dir, size: nil)
        save(SetupView(engine: engine, onDone: {}), "setup", dir, size: nil)
        let nav = PanelNav()
        for (name, page) in [("panel-home", PanelPage.home), ("panel-week", .week), ("panel-settings", .settings(reason: "x"))] {
            nav.page = page
            save(ControlWindowView(engine: engine, nav: nav, store: store, status: { "Off hours at home" }, onDone: {}), name, dir, size: nil)
        }
    }

    /// Handoff: start 30 min, hand off, come back to "still working", then "done", then resume.
    private static func renderHandoff(_ engine: Engine, _ dir: String) {
        let size = NSSize(width: 1280, height: 800)
        let saved = engine.state
        engine.state = PersistedState()
        engine.tick()
        engine.startSession(task: "Fix the flaky login test in the side project", minutes: 30)
        engine.state.session!.end = engine.now.addingTimeInterval(engine.secs(minutes: 25))
        engine.handOff()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        print("handoff: screen=\(engine.screen) session=\(engine.state.session == nil ? "nil" : "set") left=\(Int(engine.state.handoff?.remaining ?? -1))s used=\(engine.handoffUsedMinutes)")
        engine.harborFound = true
        engine.agentChats = [AgentChat(id: "a", name: "Flaky login test fix", host: "local", state: .working),
                             AgentChat(id: "b", name: "Sweep results summary", host: "devbox", state: .ready)]
        save(HandoffView(engine: engine), "handoff-working", dir, size: size)
        engine.agentChats[0].state = .ready
        save(HandoffView(engine: engine), "handoff-ready", dir, size: size)
        engine.agentChats[0].state = .needsYou
        save(HandoffView(engine: engine), "handoff-needs", dir, size: size)
        engine.agentChats = []; engine.harborFound = false
        save(HandoffView(engine: engine), "handoff-noharbor", dir, size: size)
        engine.resumeHandoff()
        print("resume: screen=\(engine.screen) handoff=\(engine.state.handoff == nil ? "nil" : "set") remaining=\(Int(engine.remaining ?? -1))s chain=\(engine.state.chain)")
        engine.state = saved
    }

    /// `--render-themes <dir>`: gate (filled in), cooldown and check-in for every theme.
    static func runThemes(to dir: String) {
        let store = Store(simulate: true)
        let engine = Engine(store: store, home: HomeDetector(), simulate: true)
        let size = NSSize(width: 1280, height: 800)
        for t in Theme.all {
            Theme.current = t
            engine.state = PersistedState()
            engine.tick()
            engine.draftTask = "Book flights for the conference"
            engine.draftMinutes = 30
            engine.state.gateCooldownEnd = engine.now.addingTimeInterval(-1)
            engine.state.gateReadyAt = engine.now.addingTimeInterval(-1)
            save(GateView(engine: engine), "\(t.id)-gate", dir, size: size)

            engine.draftTask = ""; engine.draftMinutes = nil
            engine.state.chain = 3
            engine.state.sittingStart = engine.now.addingTimeInterval(-6 * 52)
            engine.state.lastTask = "Book flights for the conference"
            engine.state.gateCooldownEnd = engine.now.addingTimeInterval(147)
            save(GateView(engine: engine), "\(t.id)-cooldown", dir, size: size)

            engine.state.chain = 1
            engine.state.sittingStart = engine.now.addingTimeInterval(-6 * 31)
            save(CheckInView(engine: engine), "\(t.id)-checkin", dir, size: size)
            save(HeadsUpView(text: "2m left · Book flights for the conference"), "\(t.id)-headsup", dir, size: NSSize(width: 380, height: 58))
        }
    }

    private static func save<V: View>(_ view: V, _ name: String, _ dir: String, size: NSSize?) {
        let host = NSHostingView(rootView: view)
        let s = size ?? host.fittingSize
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: s), styleMask: [.borderless], backing: .buffered, defer: false)
        w.contentView = host
        w.backgroundColor = .windowBackgroundColor
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        host.frame = NSRect(origin: .zero, size: s)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
    }
}
