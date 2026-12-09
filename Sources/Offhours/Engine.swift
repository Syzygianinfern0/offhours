import Foundation
import Combine

/// The rules. Everything time-related goes through here so --simulate can speed it up.
@MainActor
final class Engine: ObservableObject {
    enum Screen: Equatable { case none, gate, checkIn, handoff }

    @Published private(set) var screen: Screen = .none
    @Published var state: PersistedState
    @Published var config: Config
    @Published private(set) var now = Date()

    let store: Store
    let home: HomeDetector
    let simulate: Bool
    /// Time compression: 1 = real time. In --simulate, 10 means one "minute" lasts 6 seconds.
    let scale: Double
    var simHome = true
    var simOffHours = true

    // Gate draft lives here so it survives the overlay being rebuilt (display changes).
    @Published var draftTask = ""
    @Published var draftMinutes: Int? = nil
    @Published var draftCustom = 30
    @Published var urgentMode = false

    var onScreenChange: ((Screen) -> Void)?
    var onSleepDisplay: (() -> Void)?
    var onKeepAwake: ((Bool) -> Void)?

    // Handoff (see Handoff.swift): the watched Harbor chats and polling bookkeeping.
    @Published var agentChats: [AgentChat] = []
    @Published var harborFound = true
    var lastAgentBusy = Date()
    var lastHarborPoll = Date.distantPast
    var harborPolling = false

    private var lastTick = Date()
    private var lastSave = Date.distantPast
    private var awayStart: Date?

    init(store: Store, home: HomeDetector, simulate: Bool) {
        self.store = store
        self.home = home
        self.simulate = simulate
        self.scale = simulate ? 10 : 1
        var cfg = store.loadConfig()
        cfg.sanitize()
        self.config = cfg
        Theme.current = Theme.named(cfg.theme)
        self.state = store.loadState() ?? PersistedState()

        let t = Date()
        if state.overlayVisible {
            // The app went away while a gate was up (force quit, crash, kill). launchd brought it back.
            log(event: "relaunch", note: "app restarted while a prompt was showing")
        }
        if t.timeIntervalSince(state.lastSeen) >= breakSeconds {
            resetSitting(endedBy: "putAway", at: state.lastSeen)
        }
        lastTick = t
        now = t
    }

    // MARK: time helpers

    func secs(minutes: Double) -> TimeInterval { minutes * 60 / scale }
    func secs(_ s: Double) -> TimeInterval { s / scale }

    var isWorkTime: Bool {
        if simulate { return !simOffHours }
        return Self.isWorkTime(now, config)
    }

    static func isWorkTime(_ d: Date, _ c: Config) -> Bool {
        let cal = Calendar.current
        guard c.workdays.contains(cal.component(.weekday, from: d)) else { return false }
        let m = cal.component(.hour, from: d) * 60 + cal.component(.minute, from: d)
        return m >= c.workStart && m < c.workEnd
    }

    /// If the network can't be determined (e.g. Wi-Fi reconnecting after wake), keep the last answer.
    var isHome: Bool {
        if simulate { return simHome }
        if let h = home.isHome(config.homeNetworks) {
            if state.lastHome != h { state.lastHome = h }
            return h
        }
        return state.lastHome ?? false
    }

    /// Away this long ends the sitting. Never shorter than 3x the pending cooldown.
    var breakSeconds: TimeInterval {
        let base = Double(config.breakMinutes) * 60
        let cd = Double(config.cooldown(forChain: state.chain)) * 3
        return max(base, cd) / scale
    }
    var isPaused: Bool { (state.pausedUntil ?? .distantPast) > now }
    var guarded: Bool { !isWorkTime && isHome && !isPaused }
    var needsSetup: Bool { !simulate && config.homeNetworks.isEmpty }

    var remaining: TimeInterval? { state.session.map { max(0, $0.end.timeIntervalSince(now)) } }
    var sittingMinutes: Double {
        guard let s = state.sittingStart else { return 0 }
        return now.timeIntervalSince(s) * scale / 60
    }

    var urgentLeftToday: Int {
        let cal = Calendar.current
        let used = state.urgentUses.filter { cal.isDate($0, inSameDayAs: now) }.count
        return max(0, config.urgentPerDay - used)
    }

    var inGrace: Bool { (state.graceUntil ?? .distantPast) > now }
    /// No wrap-up before the first session of a sitting: nothing is running yet to wrap up.
    var graceLeft: Int {
        if screen == .gate && state.chain == 0 { return 0 }
        return max(0, config.gracePerBlock - state.graceUsed)
    }

    /// Small non-blocking banner text, if any.
    var headsUp: String? {
        if guarded, inGrace, let g = state.graceUntil {
            return "Wrap up · \(Self.fmt(g.timeIntervalSince(now))) until the screen comes back"
        }
        let lead = secs(minutes: Double(config.headsUpMinutes))
        if guarded, let s = state.session, let r = remaining, r <= lead, s.end > now {
            return "\(Self.fmt(r)) left · \(s.task)"
        }
        if !simulate, isWorkTime, isHome {
            let cal = Calendar.current
            let m = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
            let left = config.workEnd - m
            if left > 0 && left <= config.headsUpMinutes {
                return "Workday ends in \(left) min. After that you'll be asked what you're doing."
            }
        }
        return nil
    }

    static func fmt(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        if s >= 3600 { return "\(s / 3600)h \((s % 3600) / 60)m" }
        if s >= 60 { return "\((s + 59) / 60)m" }
        return "\(s)s"
    }

    // MARK: loop

    func tick() {
        let t = Date()
        let gap = t.timeIntervalSince(lastTick)
        if gap >= breakSeconds {
            // We were not running (system sleep, frozen). Treat it as being away.
            resetSitting(endedBy: "putAway", at: lastTick)
        }
        lastTick = t
        now = t
        state.lastSeen = t
        evaluate()
        handoffTick()
        if t.timeIntervalSince(lastSave) > 15 { persist() }
    }

    /// Gray from the first "I need more time" until the sitting ends or color is brought back.
    var wantsGray: Bool { !isWorkTime && !isPaused && state.overran && !state.colorRestored }

    /// The system filter tints the whole display and can't spare individual windows, so it is
    /// lifted while one of our full-screen prompts is up (they cover every screen anyway).
    private func syncGrayscale() {
        guard !simulate, Grayscale.available else { return }
        if wantsGray && screen == .none {
            if !Grayscale.isOn { Grayscale.set(true); state.weGrayed = true; persist() }
        } else if state.weGrayed {
            Grayscale.set(false); state.weGrayed = false; persist()
        }
    }

    func bringBackColor() {
        guard wantsGray else { return }
        state.colorRestored = true
        log(event: "color", note: "brought back color")
        persist()
        evaluate()
    }

    func evaluate() {
        defer { syncGrayscale() }
        if let s = state.session, now >= s.end {
            finishSegment(endedBy: "timeUp", at: s.end)
            if guarded { state.pendingCheckIn = true }
        }
        guard guarded else {
            if isWorkTime {
                if state.session != nil { finishSegment(endedBy: "workHours", at: now) }
                endHandoff(reason: "work hours started")
                state.chain = 0
                state.sittingStart = nil
                state.pendingCheckIn = false
                state.overran = false
                state.colorRestored = false
                state.graceUsed = 0
                state.graceUntil = nil
                state.graceCooldownLeft = nil
                clearGate()
            }
            // Not home / paused: hide, but keep the check-in and cooldown so a network blip
            // or a pause doesn't reset them.
            set(.none)
            return
        }
        if state.session != nil { set(.none); return }
        if inGrace { set(.none); return }
        if state.graceUntil != nil { endGrace() }
        if state.handoff != nil { set(.handoff); return }
        if state.pendingCheckIn { set(.checkIn); return }
        prepareGate()
        set(.gate)
    }

    private func set(_ s: Screen) {
        if screen != s {
            screen = s
            state.overlayVisible = s != .none
            persist()
            onScreenChange?(s)
        }
    }

    private func prepareGate() {
        guard state.gateCooldownEnd == nil else { return }
        let cd = Double(config.cooldown(forChain: state.chain))
        let cdEnd = now.addingTimeInterval(secs(cd))
        state.gateCooldownEnd = cdEnd
        state.gateReadyAt = cdEnd.addingTimeInterval(max(1.5, secs(Double(config.gateDelaySeconds))))
        persist()
    }

    func clearGate() {
        state.gateCooldownEnd = nil
        state.gateReadyAt = nil
    }

    /// Hide the blocking screen for a short wrap-up (pause a video, save work). Limited per block.
    func startGrace() {
        guard screen != .none, graceLeft > 0 else { return }
        state.graceUsed += 1
        state.graceUntil = now.addingTimeInterval(secs(Double(config.graceSeconds)))
        if let cd = state.gateCooldownEnd, cd > now { state.graceCooldownLeft = cd.timeIntervalSince(now) }
        urgentMode = false
        log(event: "grace", note: screen == .checkIn ? "check-in" : "gate")
        persist()
        evaluate()
    }

    /// The wrap-up ran out: the screen comes back, and the Start delay runs again in front of you.
    private func endGrace() {
        state.graceUntil = nil
        if let left = state.graceCooldownLeft {
            // The pause didn't run while you were wrapping up: pick it up where it stopped.
            state.graceCooldownLeft = nil
            let cdEnd = now.addingTimeInterval(left)
            state.gateCooldownEnd = cdEnd
            state.gateReadyAt = cdEnd.addingTimeInterval(max(1.5, secs(Double(config.gateDelaySeconds))))
        } else if let ready = state.gateReadyAt {
            let cdEnd = max(state.gateCooldownEnd ?? now, now)
            state.gateReadyAt = max(ready, cdEnd.addingTimeInterval(max(1.5, secs(Double(config.gateDelaySeconds)))))
        }
        persist()
    }

    func persist() {
        lastSave = Date()
        store.save(state)
    }

    // MARK: actions

    var maxMinutesNow: Int { config.maxMinutes(forChain: state.chain) }

    func startSession(task: String, minutes: Int, kind: String = "normal") {
        let m = kind == "urgent" ? minutes : min(minutes, maxMinutesNow)
        state.session = Session(task: task, kind: kind, start: now,
                                end: now.addingTimeInterval(secs(minutes: Double(m))),
                                plannedMinutes: m, chainIndex: state.chain)
        if state.chain == 0 { state.sittingStart = now }
        state.chain += 1
        state.lastTask = task
        state.pendingCheckIn = false
        state.graceUsed = 0
        state.graceUntil = nil
        state.graceCooldownLeft = nil
        draftTask = ""; draftMinutes = nil; urgentMode = false
        clearGate()
        persist()
        evaluate()
    }

    func startUrgent(reason: String) {
        state.urgentUses.append(now)
        state.urgentUses = state.urgentUses.filter { now.timeIntervalSince($0) < 7 * 86400 }
        log(event: "urgent", note: reason)
        startSession(task: "Urgent: \(reason)", minutes: config.urgentMinutes, kind: "urgent")
    }

    /// Sessions earlier in this sitting, newest first: the first plan, then what you said you
    /// needed more time for. The first session is always kept, even past the limit.
    func sittingExtensions(limit: Int = 4) -> [LogRecord] {
        guard let start = state.sittingStart else { return [] }
        var seen = Set<Int>()
        let all = store.readLog()
            .filter { $0.type == "session" && $0.kind != "urgent"
                && ($0.start ?? .distantPast) >= start.addingTimeInterval(-1) && !($0.task ?? "").isEmpty }
            .filter { seen.insert($0.chainIndex ?? 0).inserted }  // a hand-off logs one session in parts
        guard let first = all.first(where: { ($0.chainIndex ?? 0) == 0 }) else {
            return Array(all.suffix(limit).reversed())
        }
        let rest = all.filter { ($0.chainIndex ?? 0) > 0 }.suffix(limit - 1)
        return Array(rest.reversed()) + [first]
    }

    /// Extensions already taken this sitting (segments after the first).
    var extensionsThisSitting: Int { max(0, state.chain - 1) }

    /// From the check-in screen: wants more time. Goes to the gate (with escalated cooldown).
    func requestMoreTime() {
        state.overran = true
        state.pendingCheckIn = false
        clearGate()
        evaluate()
    }

    /// "I'm done": end any session and sleep the display.
    func done() {
        if state.session != nil { finishSegment(endedBy: "done", at: now) }
        endHandoff(reason: "done for tonight")
        log(event: "done", note: nil)
        state.pendingCheckIn = false
        state.graceUntil = nil
        state.graceCooldownLeft = nil
        clearGate()
        persist()
        evaluate()
        onSleepDisplay?()
        if simulate { awayBegan() }
    }

    func pause(minutes: Int, reason: String) {
        let m = min(minutes, config.pauseMaxMinutes)
        state.pausedUntil = now.addingTimeInterval(secs(minutes: Double(m)))
        log(event: "pause", note: "\(m) min: \(reason)")
        persist()
        evaluate()
    }

    func saveConfig(_ c: Config, reason: String) {
        config = c
        Theme.current = Theme.named(c.theme)
        store.save(c)
        log(event: "settings", note: reason)
        evaluate()
    }

    // MARK: away tracking

    func awayBegan() {
        if awayStart == nil { awayStart = Date() }
    }

    func awayEnded() {
        home.invalidate()
        guard let a = awayStart else { return }
        awayStart = nil
        let t = Date()
        if t.timeIntervalSince(a) >= breakSeconds {
            resetSitting(endedBy: "putAway", at: a)
        } else if let ready = state.gateReadyAt {
            // Short absence: the Start delay always runs again in front of you.
            let cdEnd = max(state.gateCooldownEnd ?? t, t)
            state.gateReadyAt = max(ready, cdEnd.addingTimeInterval(max(1.5, secs(Double(config.gateDelaySeconds)))))
            persist()
        }
        tick()
    }

    /// Simulate mode helper: pretend the laptop was closed for longer than the break.
    func simulateLongBreak() {
        awayStart = nil
        resetSitting(endedBy: "putAway", at: Date())
        tick()
    }

    private func resetSitting(endedBy: String, at: Date) {
        // Away during a handoff is the agent's time, not a break: the session picks up where it stopped.
        guard state.handoff == nil else { return }
        if state.session != nil { finishSegment(endedBy: endedBy, at: at) }
        state.chain = 0
        state.sittingStart = nil
        state.pendingCheckIn = false
        state.overran = false
        state.colorRestored = false
        state.graceUsed = 0
        state.graceUntil = nil
        state.graceCooldownLeft = nil
        clearGate()
        persist()
    }

    func finishSegment(endedBy: String, at end: Date) {
        guard let s = state.session else { return }
        let realEnd = min(max(end, s.start), Date())
        // Store real wall-clock duration scaled back up so the log reads in "minutes" in sim mode too.
        let scaledEnd = s.start.addingTimeInterval(realEnd.timeIntervalSince(s.start) * scale)
        store.append(LogRecord(type: "session", at: Date(), task: s.task, kind: s.kind, start: s.start,
                               end: scaledEnd, plannedMinutes: s.plannedMinutes, chainIndex: s.chainIndex,
                               endedBy: endedBy))
        state.session = nil
    }

    func log(event: String, note: String?) {
        store.append(LogRecord(type: "event", at: Date(), event: event, note: note))
    }
}
