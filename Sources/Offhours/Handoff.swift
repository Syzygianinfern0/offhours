import Foundation
import IOKit.pwr_mgt

// MARK: - Harbor: read-only view of its chats

/// One agent chat as Harbor last saw it.
struct AgentChat: Equatable, Identifiable {
    /// `waiting`: the turn ended but background work (shells, monitors, subagents) is still running.
    enum State { case working, waiting, needsYou, ready, stopped, unknown }
    var id: String
    var name: String
    var host: String
    var state: State
}

/// Harbor (the agent manager) saves every chat's live status to its `sessions.json` every few seconds.
/// Offhours only reads that file; it never writes to it.
enum Harbor {
    static var sessionsURL: URL {
        if let p = ProcessInfo.processInfo.environment["OFFHOURS_HARBOR_SESSIONS"], !p.isEmpty {
            return URL(fileURLWithPath: p)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Harbor/sessions.json")
    }

    struct Snapshot { var chats: [AgentChat]; var savedAt: Date }

    /// nil when Harbor isn't installed or the file can't be read.
    static func read() -> Snapshot? {
        let url = sessionsURL
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sessions = root["sessions"] as? [[String: Any]] else { return nil }
        let saved = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        let chats: [AgentChat] = sessions.compactMap { s in
            guard let id = s["id"] as? String,
                  // Every agent Harbor runs (Claude Code, Codex, OpenCode, ...); plain terminals aren't agents.
                  let launcher = s["launcher"] as? String, launcher != "shell" else { return nil }
            let status = s["status"] as? String ?? ""
            let activity = s["activity"] as? String ?? ""
            let state: AgentChat.State
            switch (status, activity) {
            case ("closed", _), (_, "closed"), (_, "error"): state = .stopped
            case ("unreachable", _), ("checking", _): state = .unknown
            case (_, "attention"): state = .needsYou
            case (_, "working"), (_, "starting"): state = .working
            case (_, "background"): state = .waiting
            case (_, "idle"): state = .ready
            default: state = .unknown
            }
            return AgentChat(id: id, name: (s["name"] as? String) ?? "Chat", host: (s["host"] as? String) ?? "local", state: state)
        }
        return Snapshot(chats: chats, savedAt: saved)
    }
}

// MARK: - Keeping the Mac awake while an agent works

/// Stops idle sleep (not display sleep). Closing the lid still sleeps the Mac.
final class KeepAwake {
    private var id: IOPMAssertionID = 0
    private(set) var on = false

    func set(_ want: Bool) {
        guard want != on else { return }
        if want {
            on = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                             IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                             "Offhours: an agent is working while you're away" as CFString,
                                             &id) == kIOReturnSuccess
        } else {
            IOPMAssertionRelease(id)
            on = false
        }
    }
}

// MARK: - Engine: handoff

extension Engine {
    var canHandOff: Bool { state.session != nil && guarded }

    /// What the handed-off agents are doing, for the screen you see when you come back.
    enum HandoffStatus { case needsYou, ready, working, noAgents, noHarbor }

    var handoffStatus: HandoffStatus {
        if !harborFound { return .noHarbor }
        if agentChats.isEmpty { return .noAgents }
        if agentChats.contains(where: { $0.state == .needsYou }) { return .needsYou }
        if agentChats.contains(where: { $0.state == .working || $0.state == .waiting || $0.state == .unknown }) { return .working }
        return .ready
    }

    /// Minutes of your own time used so far in the handed-off session.
    var handoffUsedMinutes: Int {
        guard let h = state.handoff else { return 0 }
        return max(0, h.plannedMinutes - Int((h.remaining * scale / 60).rounded(.up)))
    }

    /// Stop the session's clock, sleep the screen, and keep the Mac awake while the agent works.
    func handOff() {
        guard let s = state.session else { return }
        stampNow()
        let left = max(0, s.end.timeIntervalSince(now))
        finishSegment(endedBy: "handoff", at: now)
        state.handoff = Handoff(task: s.task, kind: s.kind, plannedMinutes: s.plannedMinutes,
                                chainIndex: s.chainIndex, remaining: left, since: now)
        agentChats = []
        lastAgentBusy = now
        log(event: "handoff", note: "\(Self.fmt(left)) left on “\(s.task)”")
        persist()
        pollHarbor(force: true)
        evaluate()
        onSleepDisplay?()
        if simulate { awayBegan() }
    }

    /// Back at the laptop: the session continues with the time that was left.
    func resumeHandoff() {
        guard let h = state.handoff else { return }
        stampNow()
        state.handoff = nil
        log(event: "handoffBack", note: "agent time \(Self.fmt(now.timeIntervalSince(h.since))), \(chatSummary)")
        let left = max(h.remaining, secs(30))
        state.session = Session(task: h.task, kind: h.kind, start: now, end: now.addingTimeInterval(left),
                                plannedMinutes: h.plannedMinutes, chainIndex: h.chainIndex)
        state.pendingCheckIn = false
        clearGate()
        agentChats = []
        onKeepAwake?(false)
        persist()
        evaluate()
    }

    /// The agent is still working: close it again. Free, and the handoff carries on.
    func handoffSleepAgain() {
        onSleepDisplay?()
        if simulate { awayBegan() }
    }

    /// Ends the handoff without resuming (done for tonight, or work hours started).
    func endHandoff(reason: String) {
        guard state.handoff != nil else { return }
        state.handoff = nil
        log(event: "handoffEnd", note: "\(reason), \(chatSummary)")
        agentChats = []
        onKeepAwake?(false)
        persist()
    }

    private var chatSummary: String {
        agentChats.isEmpty ? "no agents seen" : agentChats.map { "\($0.name): \($0.state)" }.joined(separator: "; ")
    }

    /// Called every tick. Reads Harbor every few seconds: during a handoff to watch its chats, and
    /// otherwise to remember which chats you've been using, so a handoff can pick them up.
    func handoffTick() {
        pollHarbor(force: false)
    }

    func pollHarbor(force: Bool) {
        guard !harborPolling else { return }
        let every: TimeInterval = state.handoff != nil ? 3 : 5
        guard force || now.timeIntervalSince(lastHarborPoll) >= every else { return }
        lastHarborPoll = now
        harborPolling = true
        DispatchQueue.global(qos: .utility).async {
            let snap = Harbor.read()
            DispatchQueue.main.async { MainActor.assumeIsolated { self.applyHarbor(snap) } }
        }
    }

    private func applyHarbor(_ snap: Harbor.Snapshot?) {
        harborPolling = false
        let chats = snap?.chats ?? []
        rememberWorking(chats)
        guard var h = state.handoff else { return }
        harborFound = snap != nil
        // Watch every chat that actively works at any point during the handoff, and every chat that
        // worked this sitting (or just before it) and is now waiting on background work. A chat that
        // was already only waiting before then isn't picked up: it may have been parked there for days.
        // Once watched, waiting still counts as busy.
        let since = (state.sittingStart ?? h.since).addingTimeInterval(-secs(minutes: 5))
        let newlyBusy = chats.filter { c in
            guard !h.chats.contains(c.id) else { return false }
            if c.state == .working { return true }
            return c.state == .waiting && (state.chatsSeenWorking[c.id] ?? .distantPast) >= since
        }.map(\.id)
        if !newlyBusy.isEmpty {
            h.chats.append(contentsOf: newlyBusy)
            state.handoff = h
            persist()
        }
        let watched = h.chats.compactMap { id in chats.first { $0.id == id } }
        if watched != agentChats { agentChats = watched }

        if watched.contains(where: { $0.state == .working || $0.state == .waiting }) { lastAgentBusy = now }
        // Stay awake while an agent works, and a little after (it may pick up again); never past the cap.
        let quietFor = now.timeIntervalSince(lastAgentBusy)
        let capped = now.timeIntervalSince(h.since) >= secs(minutes: Double(config.handoffMaxHours * 60))
        onKeepAwake?(!capped && quietFor < secs(minutes: 10))
    }

    /// Note when each chat was last seen working; forget chats not seen working for a day.
    private func rememberWorking(_ chats: [AgentChat]) {
        var seen = state.chatsSeenWorking
        for c in chats where c.state == .working { seen[c.id] = now }
        seen = seen.filter { now.timeIntervalSince($0.value) < 24 * 3600 }
        if seen != state.chatsSeenWorking { state.chatsSeenWorking = seen }
    }
}
