import Foundation

// MARK: - Config (user rules)

struct HomeNetwork: Codable, Hashable, Identifiable {
    var id = UUID()
    var label: String
    var ssid: String?
    var gatewayMAC: String?
}

struct Config: Codable {
    /// Minutes after midnight.
    var workStart = 8 * 60 + 30
    var workEnd = 16 * 60 + 30
    /// Calendar weekdays (1 = Sunday ... 7 = Saturday) that have work hours.
    var workdays: [Int] = [2, 3, 4, 5, 6]
    var homeNetworks: [HomeNetwork] = []
    /// At home, work hours are guarded too, unless you've said you're working from home today.
    var guardWorkHoursAtHome = true
    /// "Working from home today" waits this long, on top of typing out a paragraph.
    var wfhFrictionSeconds = 180
    /// On workdays, until you've left home, no session may be longer than this. 0 turns it off.
    var morningCapMinutes = 5
    /// "Just a meeting, then I'm leaving": longest you can pick, once a day.
    var meetingMaxMinutes = 90
    var meetingsPerDay = 1
    /// Minutes after midnight when the morning cap starts (so late-night sittings aren't capped).
    var morningStart = 4 * 60

    /// Being away (lid closed, locked, asleep) this long ends the sitting and resets escalation.
    /// The effective break is never shorter than 3x the current cooldown, so sleeping the
    /// screen through a cooldown is never better than waiting it out.
    var breakMinutes = 10
    /// The Start button stays disabled this long after the form appears.
    var gateDelaySeconds = 15
    var minTaskChars = 4
    /// Cooldown before the form, indexed by how many segments this sitting already had (last value repeats).
    var cooldownSeconds: [Int] = [0, 0, 120, 180, 300]
    /// Longest session you may pick, same indexing.
    var maxMinutes: [Int] = [180, 30, 15, 10]
    var urgentPerDay = 2
    var urgentMinutes = 20
    var settingsFrictionSeconds = 60
    var pauseFrictionSeconds = 120
    var pauseMaxMinutes = 120
    var headsUpMinutes = 2
    /// "Wrap up" on a blocking screen hides it this long (to pause a video, save, close things).
    var graceSeconds = 30
    /// How many wrap-ups each block allows. Resets when a session starts or the sitting ends.
    var gracePerBlock = 2
    var theme = "ember"
    /// Handoff keeps the Mac awake at most this long, even if an agent never finishes.
    var handoffMaxHours = 6

    init() {}

    // Tolerant decoding: missing keys fall back to defaults so the file can evolve.
    init(from decoder: Decoder) throws {
        let d = Config()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        workStart = try c.decodeIfPresent(Int.self, forKey: .workStart) ?? d.workStart
        workEnd = try c.decodeIfPresent(Int.self, forKey: .workEnd) ?? d.workEnd
        workdays = try c.decodeIfPresent([Int].self, forKey: .workdays) ?? d.workdays
        homeNetworks = try c.decodeIfPresent([HomeNetwork].self, forKey: .homeNetworks) ?? d.homeNetworks
        guardWorkHoursAtHome = try c.decodeIfPresent(Bool.self, forKey: .guardWorkHoursAtHome) ?? d.guardWorkHoursAtHome
        wfhFrictionSeconds = try c.decodeIfPresent(Int.self, forKey: .wfhFrictionSeconds) ?? d.wfhFrictionSeconds
        morningCapMinutes = try c.decodeIfPresent(Int.self, forKey: .morningCapMinutes) ?? d.morningCapMinutes
        morningStart = try c.decodeIfPresent(Int.self, forKey: .morningStart) ?? d.morningStart
        meetingMaxMinutes = try c.decodeIfPresent(Int.self, forKey: .meetingMaxMinutes) ?? d.meetingMaxMinutes
        meetingsPerDay = try c.decodeIfPresent(Int.self, forKey: .meetingsPerDay) ?? d.meetingsPerDay
        breakMinutes = try c.decodeIfPresent(Int.self, forKey: .breakMinutes) ?? d.breakMinutes
        gateDelaySeconds = try c.decodeIfPresent(Int.self, forKey: .gateDelaySeconds) ?? d.gateDelaySeconds
        minTaskChars = try c.decodeIfPresent(Int.self, forKey: .minTaskChars) ?? d.minTaskChars
        cooldownSeconds = try c.decodeIfPresent([Int].self, forKey: .cooldownSeconds) ?? d.cooldownSeconds
        maxMinutes = try c.decodeIfPresent([Int].self, forKey: .maxMinutes) ?? d.maxMinutes
        urgentPerDay = try c.decodeIfPresent(Int.self, forKey: .urgentPerDay) ?? d.urgentPerDay
        urgentMinutes = try c.decodeIfPresent(Int.self, forKey: .urgentMinutes) ?? d.urgentMinutes
        settingsFrictionSeconds = try c.decodeIfPresent(Int.self, forKey: .settingsFrictionSeconds) ?? d.settingsFrictionSeconds
        pauseFrictionSeconds = try c.decodeIfPresent(Int.self, forKey: .pauseFrictionSeconds) ?? d.pauseFrictionSeconds
        pauseMaxMinutes = try c.decodeIfPresent(Int.self, forKey: .pauseMaxMinutes) ?? d.pauseMaxMinutes
        headsUpMinutes = try c.decodeIfPresent(Int.self, forKey: .headsUpMinutes) ?? d.headsUpMinutes
        graceSeconds = try c.decodeIfPresent(Int.self, forKey: .graceSeconds) ?? d.graceSeconds
        gracePerBlock = try c.decodeIfPresent(Int.self, forKey: .gracePerBlock) ?? d.gracePerBlock
        theme = try c.decodeIfPresent(String.self, forKey: .theme) ?? d.theme
        handoffMaxHours = try c.decodeIfPresent(Int.self, forKey: .handoffMaxHours) ?? d.handoffMaxHours
        sanitize()
    }

    /// Keep hand-edited values from producing a gate that can never be passed.
    mutating func sanitize() {
        maxMinutes = maxMinutes.map { max(5, $0) }
        if maxMinutes.isEmpty { maxMinutes = Config().maxMinutes }
        cooldownSeconds = cooldownSeconds.map { min(max(0, $0), 1800) }
        breakMinutes = max(1, breakMinutes)
        gateDelaySeconds = min(max(0, gateDelaySeconds), 300)
        minTaskChars = min(max(1, minTaskChars), 40)
        urgentMinutes = max(5, urgentMinutes)
        pauseMaxMinutes = max(5, pauseMaxMinutes)
        workStart = min(max(0, workStart), 1439)
        workEnd = min(max(0, workEnd), 1440)
        graceSeconds = min(max(5, graceSeconds), 120)
        gracePerBlock = min(max(0, gracePerBlock), 5)
        handoffMaxHours = min(max(1, handoffMaxHours), 12)
        wfhFrictionSeconds = min(max(0, wfhFrictionSeconds), 900)
        morningCapMinutes = morningCapMinutes <= 0 ? 0 : max(5, morningCapMinutes)
        morningStart = min(max(0, morningStart), 1439)
        meetingMaxMinutes = min(max(15, meetingMaxMinutes), 240)
        meetingsPerDay = min(max(0, meetingsPerDay), 5)
    }

    func cooldown(forChain i: Int) -> Int { cooldownSeconds.isEmpty ? 0 : cooldownSeconds[min(i, cooldownSeconds.count - 1)] }
    func maxMinutes(forChain i: Int) -> Int { maxMinutes.isEmpty ? 60 : maxMinutes[min(i, maxMinutes.count - 1)] }
}

// MARK: - Persisted runtime state (survives force quit / relaunch)

struct Session: Codable, Equatable {
    var task: String
    var kind: String          // "normal" | "urgent"
    var start: Date
    var end: Date
    var plannedMinutes: Int
    var chainIndex: Int       // 0 = first segment of this sitting
}

/// "Hand off to my agent": the session's clock is stopped while an agent works and you're away.
struct Handoff: Codable, Equatable {
    var task: String
    var kind: String
    var plannedMinutes: Int
    var chainIndex: Int
    /// Real seconds that were left on the session when you handed off.
    var remaining: TimeInterval
    var since: Date
    /// Harbor chats seen working during this handoff.
    var chats: [String] = []
}

struct PersistedState: Codable {
    var session: Session?
    var handoff: Handoff?
    /// Number of segments started in the current sitting.
    var chain = 0
    var sittingStart: Date?
    var lastTask: String?
    var pendingCheckIn = false
    var gateCooldownEnd: Date?
    var gateReadyAt: Date?
    var pausedUntil: Date?
    var urgentUses: [Date] = []
    var lastSeen = Date()
    var overlayVisible = false
    var lastHome: Bool?
    /// This sitting went past its plan ("I need more time" was pressed): screen goes gray.
    var overran = false
    /// "Bring back color" was pressed for this sitting.
    var colorRestored = false
    /// Offhours itself switched grayscale on (so it never turns off a filter you set yourself).
    var weGrayed = false
    /// A blocking screen is hidden for a short wrap-up until this time.
    var graceUntil: Date?
    /// Wrap-ups used on the current block.
    var graceUsed = 0
    /// Pause time still owed while the gate's countdown is stopped (during a wrap-up, while away,
    /// or before you've looked at the gate again).
    var graceCooldownLeft: TimeInterval?
    /// The day "Working from home today" was declared. Only counts on that same day.
    var wfhDay: Date?
    /// Last time the Mac was seen away from home. The morning cap lifts once this is today.
    var leftHomeAt: Date?
    /// "Just a meeting, then I'm leaving": no prompts until this time, then the usual rules.
    var meetingUntil: Date?
    /// When each meeting window was taken (for the once-a-day limit).
    var meetingUses: [Date] = []
    /// Harbor chat id -> last time it was seen actively working. Lets a handoff watch a chat you used
    /// this sitting even when it's only waiting on background work by the time you hand off.
    var chatsSeenWorking: [String: Date] = [:]

    init() {}

    // Tolerant decoding: a field added later must not wipe the saved escalation state.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        session = try c.decodeIfPresent(Session.self, forKey: .session)
        handoff = try c.decodeIfPresent(Handoff.self, forKey: .handoff)
        chain = try c.decodeIfPresent(Int.self, forKey: .chain) ?? 0
        sittingStart = try c.decodeIfPresent(Date.self, forKey: .sittingStart)
        lastTask = try c.decodeIfPresent(String.self, forKey: .lastTask)
        pendingCheckIn = try c.decodeIfPresent(Bool.self, forKey: .pendingCheckIn) ?? false
        gateCooldownEnd = try c.decodeIfPresent(Date.self, forKey: .gateCooldownEnd)
        gateReadyAt = try c.decodeIfPresent(Date.self, forKey: .gateReadyAt)
        pausedUntil = try c.decodeIfPresent(Date.self, forKey: .pausedUntil)
        urgentUses = try c.decodeIfPresent([Date].self, forKey: .urgentUses) ?? []
        lastSeen = try c.decodeIfPresent(Date.self, forKey: .lastSeen) ?? Date()
        overlayVisible = try c.decodeIfPresent(Bool.self, forKey: .overlayVisible) ?? false
        lastHome = try c.decodeIfPresent(Bool.self, forKey: .lastHome)
        overran = try c.decodeIfPresent(Bool.self, forKey: .overran) ?? false
        colorRestored = try c.decodeIfPresent(Bool.self, forKey: .colorRestored) ?? false
        weGrayed = try c.decodeIfPresent(Bool.self, forKey: .weGrayed) ?? false
        graceUntil = try c.decodeIfPresent(Date.self, forKey: .graceUntil)
        graceUsed = try c.decodeIfPresent(Int.self, forKey: .graceUsed) ?? 0
        graceCooldownLeft = try c.decodeIfPresent(TimeInterval.self, forKey: .graceCooldownLeft)
        wfhDay = try c.decodeIfPresent(Date.self, forKey: .wfhDay)
        leftHomeAt = try c.decodeIfPresent(Date.self, forKey: .leftHomeAt)
        meetingUntil = try c.decodeIfPresent(Date.self, forKey: .meetingUntil)
        meetingUses = try c.decodeIfPresent([Date].self, forKey: .meetingUses) ?? []
        chatsSeenWorking = try c.decodeIfPresent([String: Date].self, forKey: .chatsSeenWorking) ?? [:]
    }
}

// MARK: - Log

struct LogRecord: Codable, Identifiable {
    var id = UUID()
    var type: String              // "session" | "event"
    var at: Date
    var task: String?
    var kind: String?
    var start: Date?
    var end: Date?
    var plannedMinutes: Int?
    var chainIndex: Int?
    var endedBy: String?
    var event: String?            // "urgent" | "pause" | "settings" | "relaunch" | "done" | "grace" | "wfh" | "meeting"
    var note: String?

    var actualMinutes: Double {
        guard let s = start, let e = end else { return 0 }
        return max(0, e.timeIntervalSince(s) / 60)
    }
}

// MARK: - Store

final class Store {
    let dir: URL
    private let enc: JSONEncoder = {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]; return e
    }()
    private let lineEnc: JSONEncoder = {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]; return e
    }()
    private let dec: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()

    init(simulate: Bool) {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        dir = base.appendingPathComponent(simulate ? "Offhours-Sim" : "Offhours", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    private var configURL: URL { dir.appendingPathComponent("config.json") }
    private var stateURL: URL { dir.appendingPathComponent("state.json") }
    private var logURL: URL { dir.appendingPathComponent("log.jsonl") }

    func loadConfig() -> Config {
        guard let data = try? Data(contentsOf: configURL), let c = try? dec.decode(Config.self, from: data) else { return Config() }
        return c
    }
    func save(_ c: Config) { try? enc.encode(c).write(to: configURL, options: .atomic) }

    func loadState() -> PersistedState? {
        guard let data = try? Data(contentsOf: stateURL) else { return nil }
        return try? dec.decode(PersistedState.self, from: data)
    }
    func save(_ s: PersistedState) { try? enc.encode(s).write(to: stateURL, options: .atomic) }

    func append(_ r: LogRecord) {
        guard var line = try? lineEnc.encode(r) else { return }
        line.append(0x0A)
        if let h = try? FileHandle(forWritingTo: logURL) {
            h.seekToEndOfFile(); h.write(line); try? h.close()
        } else {
            try? line.write(to: logURL)
        }
    }

    func readLog() -> [LogRecord] {
        guard let text = try? String(contentsOf: logURL, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { try? dec.decode(LogRecord.self, from: Data($0.utf8)) }
    }
}
