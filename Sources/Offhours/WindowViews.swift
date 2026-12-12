import SwiftUI
import Combine

// MARK: - Friction: wait, then type a sentence, before changing the rules

/// Typed phrases are compared ignoring case, punctuation and extra spaces: the words have to be right.
func phraseMatches(_ typed: String, _ phrase: String) -> Bool {
    func norm(_ s: String) -> String {
        let kept = String(String.UnicodeScalarView(s.lowercased().unicodeScalars.map {
            CharacterSet.alphanumerics.contains($0) ? $0 : " " }))
        return kept.split(whereSeparator: { $0 == " " || $0.isNewline }).joined(separator: " ")
    }
    return norm(typed) == norm(phrase)
}

/// What you type out to take a work-from-home day.
enum WorkFromHome {
    static let pledge = "I am choosing to work from home today, and I take full responsibility for it. The laptop is for work, not for browsing, videos or anything else I would not want to see in my weekly summary. If I drift, that is on me, and I will close the laptop and get back to work."
}

struct FrictionView: View {
    var title: String
    var explanation: String
    var phrase: String
    var seconds: Int
    var askReason = true
    var onPass: (String) -> Void
    var onCancel: () -> Void

    @State private var started = Date()
    @State private var now = Date()
    @State private var typed = ""
    @State private var reason = ""
    private let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    private var left: Int { max(0, seconds - Int(now.timeIntervalSince(started))) }
    private var ok: Bool {
        left == 0 && phraseMatches(typed, phrase)
            && (!askReason || reason.trimmingCharacters(in: .whitespaces).count >= 4)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title2.bold())
            Text(explanation).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if askReason {
                TextField("Why?", text: $reason).textFieldStyle(.roundedBorder)
            }
            Text("Type: \(phrase)").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextField("", text: $typed, axis: .vertical).lineLimit(1...8).textFieldStyle(.roundedBorder)
            HStack {
                Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction)
                Spacer()
                Button(left > 0 ? "Wait \(left)s" : "Continue") { onPass(reason) }
                    .disabled(!ok).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(maxWidth: 480)
        .onReceive(timer) { now = $0 }
    }
}

// MARK: - First-run setup

struct SetupView: View {
    @ObservedObject var engine: Engine
    var onDone: () -> Void
    @State private var detected: (ssid: String?, mac: String?) = (nil, nil)
    @State private var label = "Home"

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Welcome to Offhours").font(.title.bold())
            Text("Whenever you open the laptop at home, Offhours asks what you're opening it for and how long it'll take. On workday mornings it keeps sessions short until you've left. It only does this at home, so it needs to learn your home network.")
                .fixedSize(horizontal: false, vertical: true)
            GroupBox {
                VStack(alignment: .leading, spacing: 6) {
                    LabeledContent("Wi-Fi name", value: detected.ssid ?? (engine.home.locationAuthorized ? "not on Wi-Fi" : "hidden until Location is allowed"))
                    LabeledContent("Router ID", value: detected.mac ?? "not found")
                }.padding(6)
            }
            if !engine.home.locationAuthorized {
                Text("Optional: allow Location so Offhours can read the Wi-Fi name. Without it, Offhours still recognizes your router.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Allow Location…") {
                    engine.home.requestLocationPermission()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { refresh() }
                }
            }
            HStack {
                TextField("Label", text: $label).textFieldStyle(.roundedBorder).frame(width: 160)
                Button("Refresh") { refresh() }
                Spacer()
                Button("I'm at home. Remember this network") {
                    var c = engine.config
                    c.homeNetworks.append(HomeNetwork(label: label, ssid: detected.ssid, gatewayMAC: detected.mac))
                    engine.saveConfig(c, reason: "setup: added home network")
                    onDone()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(detected.ssid == nil && detected.mac == nil)
            }
            Text("Work hours and other rules can be changed later from the menu bar (with some friction).")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(26)
        .frame(width: 540)
        .onAppear { refresh() }
    }

    private func refresh() { detected = engine.home.current(force: true) }
}

// MARK: - Settings

struct SettingsView: View {
    @ObservedObject var engine: Engine
    var reason: String
    var onClose: () -> Void
    @State private var c: Config = Config()
    @State private var loaded = false

    private let dayNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    var body: some View {
        Form {
            Section("Work hours") {
                DatePicker("Start", selection: minuteBinding(\.workStart), displayedComponents: .hourAndMinute)
                DatePicker("End", selection: minuteBinding(\.workEnd), displayedComponents: .hourAndMinute)
                HStack {
                    ForEach(1...7, id: \.self) { d in
                        Toggle(dayNames[d - 1], isOn: Binding(
                            get: { c.workdays.contains(d) },
                            set: { on in if on { c.workdays.append(d) } else { c.workdays.removeAll { $0 == d } } }))
                        .toggleStyle(.button)
                    }
                }
                Toggle("Guard work hours at home too", isOn: $c.guardWorkHoursAtHome)
                Text(c.guardWorkHoursAtHome
                     ? "At home, Offhours asks all day. On a day you work from home or have a meeting first, choose Staying home today… on the prompt or in the menu."
                     : "No prompts during work hours, even at home.")
                    .font(.caption).foregroundStyle(.secondary)
                Stepper(c.morningCapMinutes > 0
                        ? "Workday mornings: \(c.morningCapMinutes) min at a time until you leave home"
                        : "Workday mornings: no extra limit",
                        value: $c.morningCapMinutes, in: 0...60, step: 5)
            }
            Section("Home networks") {
                ForEach(c.homeNetworks) { n in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(n.label)
                            Text([n.ssid.map { "Wi-Fi: \($0)" }, n.gatewayMAC.map { "Router: \($0)" }].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Remove") { c.homeNetworks.removeAll { $0.id == n.id } }
                    }
                }
                Button("Add the network I'm on now") {
                    let d = engine.home.current(force: true)
                    c.homeNetworks.append(HomeNetwork(label: d.ssid ?? "Home", ssid: d.ssid, gatewayMAC: d.mac))
                }
            }
            Section("Look") {
                Picker("Color theme", selection: $c.theme) {
                    ForEach(Theme.all, id: \.id) { Text($0.name).tag($0.id) }
                }
            }
            Section("Rules") {
                Stepper("A break of \(c.breakMinutes) min ends a sitting", value: $c.breakMinutes, in: 1...60)
                Stepper("Start button waits \(c.gateDelaySeconds)s", value: $c.gateDelaySeconds, in: 3...120)
                Stepper("Urgent sessions: \(c.urgentPerDay) per day", value: $c.urgentPerDay, in: 0...5)
                Text("Cooldowns by extension: \(c.cooldownSeconds.map { "\($0)s" }.joined(separator: ", "))\nMax minutes by extension: \(c.maxMinutes.map(String.init).joined(separator: ", "))\nEdit these in config.json.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button("Cancel", action: onClose)
                Spacer()
                Button("Save") { engine.saveConfig(c, reason: reason); onClose() }.keyboardShortcut(.defaultAction)
            }
        }
        .formStyle(.grouped)
        .onAppear { if !loaded { c = engine.config; loaded = true } }
    }

    private func minuteBinding(_ kp: WritableKeyPath<Config, Int>) -> Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: c[keyPath: kp] / 60, minute: c[keyPath: kp] % 60, second: 0, of: Date()) ?? Date() },
            set: { d in
                let comps = Calendar.current.dateComponents([.hour, .minute], from: d)
                c[keyPath: kp] = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
            })
    }
}

// MARK: - Weekly summary

struct SummaryView: View {
    let records: [LogRecord]

    private var week: [LogRecord] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: Date())!
        return records.filter { $0.at >= cutoff }
    }
    private var sessions: [LogRecord] { week.filter { $0.type == "session" } }
    private var total: Double { sessions.reduce(0) { $0 + $1.actualMinutes } }
    private var planned: Double { sessions.filter { ($0.chainIndex ?? 0) == 0 }.reduce(0) { $0 + $1.actualMinutes } }
    private var extensions: Int { sessions.filter { ($0.chainIndex ?? 0) > 0 }.count }
    private func count(_ e: String) -> Int { week.filter { $0.event == e }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Last 7 days, guarded hours").font(.title2.bold())
            HStack(spacing: 12) {
                stat(hm(total), "on the laptop")
                stat(hm(total - planned), "from extensions")
                stat("\(extensions)", "extensions")
            }
            HStack(spacing: 12) {
                stat("\(count("urgent")) / \(count("wfh")) / \(count("meeting"))", "urgent / home days / meetings")
                stat("\(count("pause")) / \(count("color"))", "pauses / color back")
                stat("\(count("settings") + count("relaunch"))", "rule changes / force quits")
            }
            Text("Sessions").font(.headline)
            List(sessions.reversed()) { r in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.task ?? "").lineLimit(1)
                        Text("\(day(r.start)) · planned \(r.plannedMinutes ?? 0) min · \(label(r))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(hm(r.actualMinutes)).monospacedDigit()
                        .foregroundStyle((r.chainIndex ?? 0) > 0 ? .orange : .primary)
                }
            }
            .frame(minHeight: 220)
        }
        .padding(24)
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(.title.bold()).monospacedDigit()
            Text(l).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
    }
    private func hm(_ m: Double) -> String {
        let t = Int(m.rounded()); return t >= 60 ? "\(t / 60)h \(t % 60)m" : "\(t)m"
    }
    private func day(_ d: Date?) -> String {
        guard let d else { return "" }
        let f = DateFormatter(); f.dateFormat = "EEE h:mm a"; return f.string(from: d)
    }
    private func label(_ r: LogRecord) -> String {
        let ext = (r.chainIndex ?? 0) > 0 ? "extension \(r.chainIndex!)" : "first"
        let how = ["timeUp": "ran out", "done": "ended early", "handoff": "handed off to an agent", "putAway": "closed laptop", "workHours": "work started", "meeting": "meeting started"][r.endedBy ?? ""] ?? (r.endedBy ?? "")
        return r.kind == "urgent" ? "urgent · \(how)" : "\(ext) · \(how)"
    }
}

@MainActor
func wfhExplanation(_ engine: Engine) -> String {
    let c = engine.config
    func t(_ m: Int) -> String {
        let d = Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
        let f = DateFormatter(); f.dateFormat = "h:mm a"; return f.string(from: d)
    }
    return "No prompts at home from \(t(c.workStart)) to \(t(c.workEnd)) today. Before and after that, Offhours works as usual. It's logged and shows up in your weekly summary."
}

// MARK: - Control window: one window, Back button on every page

enum PanelPage: Equatable {
    case home, week, settingsGate, settings(reason: String), pauseGate(minutes: Int), wfhGate
}

@MainActor
final class PanelNav: ObservableObject {
    @Published var page: PanelPage = .home
}

struct ControlWindowView: View {
    @ObservedObject var engine: Engine
    @ObservedObject var nav: PanelNav
    var store: Store
    var status: () -> String
    var onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if nav.page != .home {
                HStack {
                    Button { nav.page = .home } label: { Label("Back", systemImage: "chevron.left") }
                        .keyboardShortcut("[", modifiers: .command)
                    Spacer()
                    Text(title).font(.headline)
                    Spacer()
                    Color.clear.frame(width: 60, height: 1)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                Divider()
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(width: 580, height: 640)
    }

    private var title: String {
        switch nav.page {
        case .home: return "Offhours"
        case .week: return "This week"
        case .settingsGate, .settings: return "Settings"
        case .pauseGate: return "Pause"
        case .wfhGate: return "Staying home"
        }
    }

    @ViewBuilder private var content: some View {
        switch nav.page {
        case .home:
            home
        case .week:
            SummaryView(records: store.readLog())
        case .settingsGate:
            FrictionView(
                title: "Change your rules?",
                explanation: "You set these rules when you were thinking clearly. Wait it out, then say why.",
                phrase: "I am changing my rules on purpose",
                seconds: Int(engine.secs(Double(engine.config.settingsFrictionSeconds))),
                onPass: { reason in nav.page = .settings(reason: reason) },
                onCancel: { nav.page = .home })
                .id("settingsGate")
        case .settings(let reason):
            SettingsView(engine: engine, reason: reason, onClose: { nav.page = .home })
        case .pauseGate(let m):
            FrictionView(
                title: "Pause for \(m < 60 ? "\(m) minutes" : "\(m / 60) hour\(m > 60 ? "s" : "")")?",
                explanation: "No prompts or check-ins until the pause ends. It's logged and shows up in your weekly summary.",
                phrase: "I am choosing to turn off my guardrails",
                seconds: Int(engine.secs(Double(engine.config.pauseFrictionSeconds))),
                onPass: { reason in engine.pause(minutes: m, reason: reason); nav.page = .home },
                onCancel: { nav.page = .home })
                .id("pause\(m)")
        case .wfhGate:
            ZStack {
                OverlayBackground()
                ScrollView {
                    WorkFromHomeCard(engine: engine, width: 540,
                                     onCancel: { nav.page = .home }, onDone: { nav.page = .home })
                        .padding(.vertical, 16)
                        .frame(maxWidth: .infinity)
                }
            }
            .id("wfh")
        }
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text(status()).font(.title2.bold())
                    if let t = engine.state.session?.task ?? engine.state.handoff?.task { Text("“\(t)”").foregroundStyle(.secondary).lineLimit(2) }
                }
            }
            if engine.state.session != nil {
                HStack {
                    if engine.canHandOff {
                        Button("Hand off to my agent") { engine.handOff() }.controlSize(.large)
                            .help("Pauses your timer and turns the screen off while an agent works. When you come back, Offhours shows whether it's done.")
                    }
                    Button("Done for now · sleep laptop", action: onDone).controlSize(.large)
                }
            }
            if engine.wantsGray {
                GroupBox {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Your screen is black and white").bold()
                            Text("You went past your plan. Color comes back when this sitting ends, or now if you choose.")
                                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Button("Bring back color") { engine.bringBackColor() }
                    }.padding(6)
                }
            }
            GroupBox {
                VStack(spacing: 0) {
                    row("This week", "chart.bar") { nav.page = .week }
                    Divider()
                    row("Settings", "gearshape") { nav.page = .settingsGate }
                }
            }
            if engine.wfhAvailable {
                Button("Staying home today…") { nav.page = .wfhGate }
            }
            GroupBox("Pause Offhours") {
                HStack {
                    ForEach([30, 60, 120], id: \.self) { m in
                        Button(m < 60 ? "\(m) min" : "\(m / 60) hr") { nav.page = .pauseGate(minutes: m) }
                            .disabled(m > engine.config.pauseMaxMinutes)
                    }
                    Spacer()
                }.padding(6)
            }
            Spacer()
            Text("Open Offhours from Spotlight or Raycast any time to get this window.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(24)
    }

    private func row(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
            .padding(.vertical, 10).padding(.horizontal, 6)
        }
        .buttonStyle(.plain)
    }
}
