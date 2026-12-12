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
    /// Simulation: pretend it's a workday morning (the morning cap applies until you "leave home").
    var simMorning = false

    // Gate draft lives here so it survives the overlay being rebuilt (display changes).
    @Published var draftTask = ""
    @Published var draftMinutes: Int? = nil
    @Published var draftCustom = 30
    @Published var urgentMode = false
    @Published var wfhMode = false

    var onScreenChange: ((Screen) -> Void)?
    var onSleepDisplay: (() -> Void)?
    var onKeepAwake: ((Bool) -> Void)?

    // Handoff (see Handoff.swift): the watched Harbor chats and polling bookkeeping.
    @Published var agentChats: [AgentChat] = []
    @Published var harborFound = true
    var lastAgentBusy = Date()
    var lastHarborPoll = Date.distantPast
    var harborPolling = false

    /// The current prompt has been looked at: the screen is awake and unlocked and you've touched
    /// the keyboard or trackpad since it appeared. The pause and the Start delay only run after that.
    private(set) var promptSeen = false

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

    /// Actions run between 1 s ticks: anchor their deadlines to the moment you clicked, not the last tick.
    func stampNow() { now = Date() }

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

    /// Inside work hours and let off: you're away from home, you've said you're working from home
    /// today, or work hours at home aren't guarded at all. Everything that "work hours" used to
    /// switch off (prompts, gray, handoff) goes by this.
    var workExempt: Bool {
        meetingActive || isWorkTime && (!config.guardWorkHoursAtHome || wfhToday || !isHome)
    }

    /// Inside a "just a meeting" window.
    var meetingActive: Bool { (state.meetingUntil ?? .distantPast) > now }

    var meetingsLeftToday: Int {
        let used = state.meetingUses.filter { Calendar.current.isDate($0, inSameDayAs: now) }.count
        return max(0, config.meetingsPerDay - used)
    }

    var wfhToday: Bool {
        guard let d = state.wfhDay else { return false }
        return Calendar.current.isDate(d, inSameDayAs: now)
    }

    private var minuteOfDay: Int {
        let cal = Calendar.current
        return cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
    }
    private var isWorkday: Bool { config.workdays.contains(Calendar.current.component(.weekday, from: now)) }

    /// The whole-day option: a workday before work ends, when work hours at home are guarded.
    var wholeDayAvailable: Bool {
        guard config.guardWorkHoursAtHome, !wfhToday else { return false }
        if simulate { return true }
        return isWorkday && minuteOfDay < config.workEnd
    }
    /// The meeting option: once a day, not while one is running or the whole day is already taken.
    var meetingAvailable: Bool { meetingsLeftToday > 0 && !meetingActive && !wfhToday }
    /// "Working from home today…" is offered when either option is.
    var wfhAvailable: Bool { wholeDayAvailable || meetingAvailable }

    var leftHomeToday: Bool {
        guard let d = state.leftHomeAt else { return false }
        return Calendar.current.isDate(d, inSameDayAs: now)
    }

    /// Workday, from early morning until work ends, and you haven't left home yet today:
    /// sessions are capped short so the morning goes to getting ready, not the laptop.
    var morningActive: Bool {
        guard config.morningCapMinutes > 0, !leftHomeToday, !workExempt else { return false }
        if simulate { return simMorning }
        return isWorkday && minuteOfDay >= config.morningStart && minuteOfDay < config.workEnd
    }

    /// Whether the morning cap will be back once the meeting window ends (for the heads-up text).
    private var morningActiveAfterMeeting: Bool {
        guard config.morningCapMinutes > 0, !leftHomeToday else { return false }
        if simulate { return simMorning }
        return isWorkday && minuteOfDay >= config.morningStart && minuteOfDay < config.workEnd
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
    var guarded: Bool { !workExempt && isHome && !isPaused }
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
        if isHome, meetingActive, let u = state.meetingUntil, u.timeIntervalSince(now) <= lead {
            let after = morningActiveAfterMeeting
                ? "Then it's \(config.morningCapMinutes) min at a time until you leave."
                : "Then you'll be asked what you're doing."
            return "Meeting time ends in \(Self.fmt(u.timeIntervalSince(now))). \(after)"
        }
        if !simulate, workExempt, !meetingActive, isHome {
            let left = config.workEnd - minuteOfDay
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
    var wantsGray: Bool { !workExempt && !isPaused && state.overran && !state.colorRestored }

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
        if !needsSetup, !isHome { state.leftHomeAt = now }
        if let s = state.session, now >= s.end {
            finishSegment(endedBy: "timeUp", at: s.end)
            if guarded { state.pendingCheckIn = true }
        }
        guard guarded else {
            if workExempt {
                if state.session != nil { finishSegment(endedBy: meetingActive ? "meeting" : "workHours", at: now) }
                endHandoff(reason: meetingActive ? "meeting started" : "work hours started")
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
            promptSeen = false
            state.overlayVisible = s != .none
            persist()
            onScreenChange?(s)
        }
    }

    /// The pause the gate will show, in real seconds, before its countdown has started.
    var pendingCooldown: TimeInterval {
        state.graceCooldownLeft ?? secs(Double(config.cooldown(forChain: state.chain)))
    }
    /// How long the Start button waits once the pause is over.
    var startDelay: TimeInterval { max(1.5, secs(Double(config.gateDelaySeconds))) }

    /// Starts the gate's countdowns, but only once you've looked at it (see `promptSeen`).
    /// Until then the gate shows the full pause and Start delay, frozen.
    private func prepareGate() {
        guard state.gateCooldownEnd == nil, promptSeen else { return }
        let cd = pendingCooldown
        state.graceCooldownLeft = nil
        stampNow()
        let cdEnd = now.addingTimeInterval(cd)
        state.gateCooldownEnd = cdEnd
        state.gateReadyAt = cdEnd.addingTimeInterval(startDelay)
        persist()
    }

    /// Typing on the prompt puts the full Start wait back, so it only runs out once you've stopped
    /// typing and sat with what you wrote. Only once the pause is over (the form is showing).
    func typedOnGate() {
        guard screen == .gate, let cd = state.gateCooldownEnd, cd <= Date(), state.gateReadyAt != nil else { return }
        state.gateReadyAt = Date().addingTimeInterval(startDelay)
    }

    func clearGate() {
        state.gateCooldownEnd = nil
        state.gateReadyAt = nil
    }

    /// Stop the gate's countdowns, keeping any pause still owed. They start again (and the Start
    /// delay runs in full) the next time you look at the gate.
    private func pauseGateCountdown() {
        guard let cd = state.gateCooldownEnd else { return }
        state.graceCooldownLeft = max(0, cd.timeIntervalSince(Date()))
        clearGate()
        persist()
    }

    /// The app saw you at the screen with a prompt up.
    func markPromptSeen() {
        guard screen != .none, !promptSeen else { return }
        promptSeen = true
        evaluate()
    }

    /// Hide the blocking screen for a short wrap-up (pause a video, save work). Limited per block.
    func startGrace() {
        guard screen != .none, graceLeft > 0 else { return }
        stampNow()
        state.graceUsed += 1
        state.graceUntil = now.addingTimeInterval(secs(Double(config.graceSeconds)))
        pauseGateCountdown()
        urgentMode = false
        log(event: "grace", note: screen == .checkIn ? "check-in" : "gate")
        persist()
        evaluate()
    }

    /// The wrap-up ran out: the screen comes back. The pause picks up where it stopped and the
    /// Start delay runs again, both once you look at the screen.
    private func endGrace() {
        state.graceUntil = nil
        promptSeen = false
        persist()
    }

    func persist() {
        lastSave = Date()
        store.save(state)
    }

    // MARK: actions

    var maxMinutesNow: Int {
        let m = config.maxMinutes(forChain: state.chain)
        return morningActive ? min(m, config.morningCapMinutes) : m
    }

    func startSession(task: String, minutes: Int, kind: String = "normal") {
        let m = kind == "urgent" ? minutes : min(minutes, maxMinutesNow)
        stampNow()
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
        draftTask = ""; draftMinutes = nil; urgentMode = false; wfhMode = false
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
        state.graceCooldownLeft = nil
        clearGate()
        evaluate()
        // You just clicked on the screen, so you're looking at it: the pause starts now.
        markPromptSeen()
    }

    /// "I'm done": end any session and sleep the display.
    func done() {
        stampNow()
        promptSeen = false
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

    /// "Working from home today": work hours at home stop being guarded until work ends today.
    func declareWFH(reason: String) {
        stampNow()
        state.wfhDay = now
        wfhMode = false
        log(event: "wfh", note: reason)
        persist()
        evaluate()
    }

    /// "Just a meeting, then I'm leaving": no prompts for up to `meetingMaxMinutes`, then the usual
    /// rules (including the morning cap) come back.
    func declareMeeting(minutes: Int, reason: String) {
        guard meetingAvailable else { return }
        let m = min(max(5, minutes), config.meetingMaxMinutes)
        stampNow()
        state.meetingUntil = now.addingTimeInterval(secs(minutes: Double(m)))
        state.meetingUses.append(now)
        state.meetingUses = state.meetingUses.filter { now.timeIntervalSince($0) < 7 * 86400 }
        wfhMode = false
        log(event: "meeting", note: "\(m) min: \(reason)")
        persist()
        evaluate()
    }

    func pause(minutes: Int, reason: String) {
        let m = min(minutes, config.pauseMaxMinutes)
        stampNow()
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

    /// Lid closed, locked, or screen asleep. A countdown on the gate stops until you look again.
    func awayBegan() {
        if awayStart == nil { awayStart = Date() }
        promptSeen = false
        pauseGateCountdown()
    }

    func awayEnded() {
        home.invalidate()
        guard let a = awayStart else { return }
        awayStart = nil
        let t = Date()
        if t.timeIntervalSince(a) >= breakSeconds {
            resetSitting(endedBy: "putAway", at: a)
        }
        // Short absence: the countdown was stopped in awayBegan, and starts again when you look.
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
