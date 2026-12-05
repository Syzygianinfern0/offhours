import SwiftUI
import Combine

// MARK: - Friction: wait, then type a sentence, before changing the rules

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
        left == 0 && typed.lowercased().trimmingCharacters(in: .whitespaces) == phrase.lowercased()
            && (!askReason || reason.trimmingCharacters(in: .whitespaces).count >= 4)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title2.bold())
            Text(explanation).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if askReason {
                TextField("Why?", text: $reason).textFieldStyle(.roundedBorder)
            }
            Text("Type: \(phrase)").font(.callout).foregroundStyle(.secondary)
            TextField("", text: $typed).textFieldStyle(.roundedBorder)
            HStack {
                Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction)
                Spacer()
                Button(left > 0 ? "Wait \(left)s" : "Continue") { onPass(reason) }
                    .disabled(!ok).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 460)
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
            Text("Outside 8:30 AM – 4:30 PM on weekdays, and all weekend, Offhours asks what you're opening the laptop for and how long it'll take. It only does this at home, so it needs to learn your home network.")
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
            Section("Work hours (no prompts during these)") {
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
        .frame(width: 520, height: 560)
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
            Text("Last 7 days, after hours").font(.title2.bold())
            HStack(spacing: 12) {
                stat(hm(total), "on the laptop")
                stat(hm(total - planned), "from extensions")
                stat("\(extensions)", "extensions")
            }
            HStack(spacing: 12) {
                stat("\(count("urgent"))", "urgent")
                stat("\(count("pause"))", "pauses")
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
        .frame(width: 560, height: 560)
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
        let how = ["timeUp": "ran out", "done": "ended early", "putAway": "closed laptop", "workHours": "work started"][r.endedBy ?? ""] ?? (r.endedBy ?? "")
        return r.kind == "urgent" ? "urgent · \(how)" : "\(ext) · \(how)"
    }
}

// MARK: - Control panel (same actions as the menu bar icon)

struct ControlPanelView: View {
    var status: String
    var task: String?
    var onDone: () -> Void
    var onWeek: () -> Void
    var onPause: (Int) -> Void
    var onSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(status).font(.title3.bold())
            if let task { Text("“\(task)”").foregroundStyle(.secondary) }
            if task != nil { Button("Done for now · sleep laptop", action: onDone) }
            Divider()
            Button("This week…", action: onWeek)
            HStack {
                Text("Pause:")
                Button("30 min…") { onPause(30) }
                Button("1 hr…") { onPause(60) }
                Button("2 hr…") { onPause(120) }
            }
            Button("Settings…", action: onSettings)
            Text("Tip: open Offhours from Spotlight any time to get this window.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(22)
        .frame(width: 380, alignment: .leading)
    }
}
