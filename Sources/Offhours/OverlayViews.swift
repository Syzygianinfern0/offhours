import SwiftUI

// MARK: - Shared styling

struct OverlayBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [T.bgTop, T.bgBottom], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [T.glow.opacity(0.55), .clear], center: .center, startRadius: 10, endRadius: 900)
        }
        .ignoresSafeArea()
    }
}

struct Card<Content: View>: View {
    var width: CGFloat = 620
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 22) { content }
            .padding(40)
            .frame(width: width)
            .background(RoundedRectangle(cornerRadius: 22).fill(T.card))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(T.text.opacity(0.08)))
            .shadow(color: .black.opacity(0.25), radius: 30, y: 10)
            .foregroundStyle(T.text)
    }
}

struct BigButton: View {
    var title: String
    var prominent = true
    var enabled = true
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 12)
                    .fill(prominent && enabled ? T.accent : T.text.opacity(0.08)))
                .foregroundStyle(prominent && enabled ? T.onAccent : T.text.opacity(enabled ? 0.85 : 0.5))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// The screen on non-main displays: just a calm blank.
struct SecondaryScreenView: View {
    var body: some View {
        ZStack {
            OverlayBackground()
            Text("Offhours").font(.system(size: 15, weight: .medium)).foregroundStyle(T.text.opacity(0.25))
        }
    }
}

/// "Give me 30 s to wrap up": hides the screen briefly so you can pause a video or save. Limited per block.
struct GraceLink: View {
    @ObservedObject var engine: Engine
    var body: some View {
        if engine.graceLeft > 0 {
            Button("Give me \(engine.config.graceSeconds) s to wrap up (\(engine.graceLeft) left)") { engine.startGrace() }
                .buttonStyle(.plain).foregroundStyle(T.text.opacity(0.6)).font(.system(size: 13))
        }
    }
}

private func clockString(_ d: Date) -> String {
    let f = DateFormatter(); f.dateFormat = "h:mm a"; return f.string(from: d)
}

// MARK: - Gate: "What are you here to do?"

struct GateView: View {
    @ObservedObject var engine: Engine
    @State private var urgentPhrase = ""
    @State private var urgentReason = ""

    private let urgentRequired = "this is genuinely urgent"

    var body: some View {
        ZStack {
            OverlayBackground()
            if engine.urgentMode {
                urgent
            } else if engine.wfhMode {
                WorkFromHomeCard(engine: engine)
            } else if let cdEnd = engine.state.gateCooldownEnd, cdEnd > engine.now {
                cooldown(left: cdEnd.timeIntervalSince(engine.now))
            } else if engine.state.gateCooldownEnd == nil, engine.pendingCooldown > 0 {
                cooldown(left: engine.pendingCooldown)   // not started yet: waits until you look
            } else {
                form
            }
        }
        .onAppear { engine.draftCustom = min(max(5, engine.draftCustom), maxM) }
    }

    // Cooldown: nothing to do but breathe (or leave).
    private func cooldown(left: TimeInterval) -> some View {
        Card {
            Text("Take a breath.").font(.system(size: 34, weight: .bold, design: T.titleDesign))
            Text("You've been on for \(Int(engine.sittingMinutes)) minutes this sitting. Before you decide to keep going, sit with it for a moment.\n\nIs this still what you want to be doing tonight?")
                .font(.system(size: 17)).foregroundStyle(T.text.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
            Text({ let r = Int(left.rounded(.up)); return String(format: "%d:%02d", r / 60, r % 60) }())
                .font(.system(size: 56, weight: .light, design: .rounded)).monospacedDigit()
                .frame(maxWidth: .infinity)
            BigButton(title: "I'm done. Sleep the laptop") { engine.done() }
            HStack {
                GraceLink(engine: engine)
                Spacer()
                urgentLink
            }
        }
    }

    @ViewBuilder private var urgentLink: some View {
        if engine.urgentLeftToday > 0 {
            Button("Urgent… (\(engine.urgentLeftToday) left today)") { engine.urgentMode = true }
                .buttonStyle(.plain).foregroundStyle(T.warn).font(.system(size: 13))
        }
    }

    private var maxM: Int { engine.maxMinutesNow }
    private var chips: [Int] { [5, 15, 30, 60, 120].filter { $0 <= maxM } }
    private var chosen: Int? {
        guard let m = engine.draftMinutes else { return nil }
        return m == -1 ? min(engine.draftCustom, maxM) : min(m, maxM)
    }
    private var readyIn: TimeInterval {
        guard let ready = engine.state.gateReadyAt else { return engine.startDelay }   // not started yet
        return max(0, ready.timeIntervalSince(engine.now))
    }
    private var taskOK: Bool { engine.draftTask.trimmingCharacters(in: .whitespaces).count >= engine.config.minTaskChars }
    private var canStart: Bool { readyIn <= 0 && taskOK && chosen != nil }

    private var form: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                Text(headline).font(.system(size: 15, weight: .medium)).foregroundStyle(T.text.opacity(0.55))
                Text(engine.state.chain == 0 ? "What are you here to do?" : "What do you need more time for?")
                    .font(.system(size: 32, weight: .bold, design: T.titleDesign))
            }

            if engine.morningActive && engine.state.chain == 0 {
                Text("You haven't left home yet. Mornings are for getting ready, so it's \(engine.config.morningCapMinutes) minutes at a time until you're out the door.")
                    .font(.system(size: 15)).foregroundStyle(T.warn)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let last = lastTask {
                Text("Last time: “\(last)”")
                    .font(.system(size: 14)).foregroundStyle(T.text.opacity(0.55))
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            TextField("", text: $engine.draftTask, prompt: Text(placeholder).foregroundColor(T.text.opacity(0.3)), axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.plain)
                .font(.system(size: 20))
                .onChange(of: engine.draftTask) { engine.typedOnGate() }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 10).fill(T.text.opacity(0.07)))

            VStack(alignment: .leading, spacing: 10) {
                Text("For how long?").font(.system(size: 14, weight: .medium)).foregroundStyle(T.text.opacity(0.6))
                HStack(spacing: 8) {
                    ForEach(chips, id: \.self) { m in chip(m < 60 ? "\(m) min" : "\(m / 60) hr", selected: engine.draftMinutes == m) { engine.draftMinutes = m } }
                    if maxM > 5 { chip("Custom", selected: engine.draftMinutes == -1) { engine.draftMinutes = -1 } }
                }
                if engine.draftMinutes == -1 {
                    Stepper(value: $engine.draftCustom, in: 5...max(5, maxM), step: 5) {
                        Text("\(min(engine.draftCustom, maxM)) minutes").font(.system(size: 16)).monospacedDigit()
                    }
                }
                if engine.state.chain > 0 {
                    Text(engine.morningActive
                         ? "Mornings are \(maxM) minutes at a time until you leave home."
                         : "Longest you can pick right now: \(maxM) min. It gets shorter each time you extend.")
                        .font(.system(size: 13)).foregroundStyle(T.text.opacity(0.45))
                }
            }

            BigButton(title: startTitle, enabled: canStart) {
                guard let m = chosen else { return }
                engine.startSession(task: engine.draftTask.trimmingCharacters(in: .whitespaces), minutes: m)
            }

            HStack {
                Button("Never mind, sleep the laptop") { engine.done() }
                    .buttonStyle(.plain).foregroundStyle(T.text.opacity(0.6))
                Spacer()
                GraceLink(engine: engine)
                Spacer()
                urgentLink
            }
            .font(.system(size: 13))
            if engine.wfhAvailable && engine.state.chain == 0 {
                Button("Staying home today…") { engine.wfhMode = true }
                    .buttonStyle(.plain).foregroundStyle(T.text.opacity(0.45)).font(.system(size: 13))
            }
        }
    }

    private var lastTask: String? {
        guard engine.state.chain > 0, let t = engine.state.lastTask, !t.hasPrefix("Urgent:") else { return nil }
        return t
    }

    private var placeholder: String {
        lastTask != nil ? "Type it again, or what you're doing now" : "e.g. Book flights for the conference"
    }

    private var headline: String {
        let day: String
        if engine.morningActive { day = "Good morning" }
        else if engine.isWorkTime { day = "It's a workday" }
        else if Calendar.current.isDateInWeekend(engine.now) { day = "It's the weekend" }
        else { day = "Work's over" }
        return "\(day) · \(clockString(engine.now)) · you're home"
    }

    private var startTitle: String {
        if readyIn > 0 { return "Start in \(Int(readyIn.rounded(.up)))…" }
        if !taskOK { return "Write what you're doing" }
        if chosen == nil { return "Pick a time limit" }
        return "Start · \(chosen!) min"
    }

    private func chip(_ label: String, selected: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.system(size: 15, weight: .medium))
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(Capsule().fill(selected ? T.text : T.text.opacity(0.08)))
                .foregroundStyle(selected ? T.card : T.text)
        }.buttonStyle(.plain)
    }

    // Urgent path: skips the cooldown, but you have to type it out and it's logged.
    private var urgent: some View {
        Card {
            Text("Urgent").font(.system(size: 32, weight: .bold, design: T.titleDesign))
            Text("Skips the wait and gives you \(engine.config.urgentMinutes) minutes. It shows up in your weekly summary. \(engine.urgentLeftToday) left today.")
                .font(.system(size: 15)).foregroundStyle(T.text.opacity(0.7))
            TextField("", text: $urgentReason, prompt: Text("What's urgent?").foregroundColor(T.text.opacity(0.3)))
                .textFieldStyle(.plain).font(.system(size: 18)).padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(T.text.opacity(0.07)))
            Text("Type: \(urgentRequired)").font(.system(size: 13)).foregroundStyle(T.text.opacity(0.5))
            TextField("", text: $urgentPhrase)
                .textFieldStyle(.plain).font(.system(size: 18)).padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(T.text.opacity(0.07)))
            let ok = urgentPhrase.lowercased().trimmingCharacters(in: .whitespaces) == urgentRequired
                && urgentReason.trimmingCharacters(in: .whitespaces).count >= 4
            BigButton(title: "Start urgent session", enabled: ok) {
                engine.startUrgent(reason: urgentReason.trimmingCharacters(in: .whitespaces))
                urgentPhrase = ""; urgentReason = ""
            }
            Button("Back") { engine.urgentMode = false }.buttonStyle(.plain).foregroundStyle(T.text.opacity(0.6))
        }
    }
}

// MARK: - Working from home today: lots of friction on purpose

/// Two ways to stay at the laptop: the whole workday, or one meeting and then you leave.
/// Both cost the same: a wait, a reason and the full paragraph.
struct WorkFromHomeCard: View {
    enum Kind { case wholeDay, meeting }

    @ObservedObject var engine: Engine
    var width: CGFloat = 620
    var onCancel: (() -> Void)? = nil
    var onDone: (() -> Void)? = nil

    @State var kind: Kind? = nil
    @State private var meetingMinutes = 60
    @State private var opened = Date()
    @State private var reason = ""
    @State private var typed = ""

    private var chosen: Kind {
        if let kind { return kind }
        return engine.wholeDayAvailable ? .wholeDay : .meeting
    }
    private var left: TimeInterval {
        max(0, engine.secs(Double(engine.config.wfhFrictionSeconds)) - engine.now.timeIntervalSince(opened))
    }
    private var pledgeOK: Bool { phraseMatches(typed, WorkFromHome.pledge) }
    private var reasonOK: Bool { reason.trimmingCharacters(in: .whitespaces).count >= 4 }
    private var maxMeeting: Int { engine.config.meetingMaxMinutes }

    var body: some View {
        Card(width: width) {
            Text("Staying home today?").font(.system(size: 30, weight: .bold, design: T.titleDesign))
            VStack(alignment: .leading, spacing: 8) {
                option(.wholeDay, "I'm working from home the whole day",
                       engine.wholeDayAvailable ? wfhExplanation(engine) : "Not available right now.",
                       enabled: engine.wholeDayAvailable)
                option(.meeting, "Just a meeting, then I'm leaving",
                       engine.meetingAvailable
                       ? "No prompts until the time you pick, up to \(hm(maxMeeting)) from now. After that Offhours stops you again\(engine.config.morningCapMinutes > 0 ? ", and mornings go back to \(engine.config.morningCapMinutes) minutes at a time until you leave" : ""). Once a day."
                       : "Already used today.",
                       enabled: engine.meetingAvailable)
            }
            if chosen == .meeting {
                Stepper(value: $meetingMinutes, in: 15...max(15, maxMeeting), step: 5) {
                    Text("Until \(clockString(engine.now.addingTimeInterval(Double(meetingMinutes) * 60))) · \(hm(meetingMinutes))")
                        .font(.system(size: 16, weight: .medium)).monospacedDigit()
                }
            }
            TextField("", text: $reason, prompt: Text(chosen == .meeting ? "What's the meeting?" : "Why are you working from home today?").foregroundColor(T.text.opacity(0.3)))
                .textFieldStyle(.plain).font(.system(size: 17)).padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(T.text.opacity(0.07)))
            Text("Type this out:").font(.system(size: 13, weight: .medium)).foregroundStyle(T.text.opacity(0.5))
            Text(WorkFromHome.pledge)
                .font(.system(size: 14)).italic().foregroundStyle(T.text.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
            TextField("", text: $typed, axis: .vertical)
                .lineLimit(3...8)
                .textFieldStyle(.plain).font(.system(size: 15)).padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(T.text.opacity(0.07)))
            BigButton(title: buttonTitle, enabled: canGo) {
                let r = reason.trimmingCharacters(in: .whitespaces)
                if chosen == .meeting { engine.declareMeeting(minutes: meetingMinutes, reason: r) }
                else { engine.declareWFH(reason: r) }
                onDone?()
            }
            Button("Back") { engine.wfhMode = false; onCancel?() }
                .buttonStyle(.plain).foregroundStyle(T.text.opacity(0.6))
        }
        .onAppear { opened = Date(); meetingMinutes = min(60, maxMeeting) }
    }

    private var available: Bool { chosen == .meeting ? engine.meetingAvailable : engine.wholeDayAvailable }
    private var canGo: Bool { available && left <= 0 && pledgeOK && reasonOK }

    private var buttonTitle: String {
        if !available { return "Not available" }
        if !reasonOK { return chosen == .meeting ? "Name the meeting" : "Say why" }
        if !pledgeOK { return "Type the paragraph" }
        if left > 0 { let r = Int(left.rounded(.up)); return String(format: "Wait %d:%02d", r / 60, r % 60) }
        return chosen == .meeting ? "Stay until \(clockString(engine.now.addingTimeInterval(Double(meetingMinutes) * 60)))" : "Start my work-from-home day"
    }

    private func hm(_ m: Int) -> String {
        m < 60 ? "\(m) min" : (m % 60 == 0 ? "\(m / 60) hr" : "\(m / 60) hr \(m % 60) min")
    }

    private func option(_ k: Kind, _ title: String, _ detail: String, enabled: Bool) -> some View {
        let on = chosen == k
        return Button { kind = k } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: on ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 17)).foregroundStyle(on ? T.accent : T.text.opacity(0.4))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 16, weight: .semibold))
                    Text(detail).font(.system(size: 13)).foregroundStyle(T.text.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(T.text.opacity(on ? 0.09 : 0.04)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
    }
}

// MARK: - Check-in: time's up

struct CheckInView: View {
    @ObservedObject var engine: Engine
    @State var confirming = false
    var body: some View {
        ZStack {
            OverlayBackground()
            if confirming { confirm } else { checkIn }
        }
    }

    private var checkIn: some View {
        Card {
            Text("Time's up.").font(.system(size: 36, weight: .bold, design: T.titleDesign))
            VStack(alignment: .leading, spacing: 8) {
                if let t = engine.state.lastTask {
                    Text("“\(t)”").font(.system(size: 20, weight: .medium))
                }
                Text("You've been on for \(Int(engine.sittingMinutes)) minutes this sitting. Did you finish what you came for?")
                    .font(.system(size: 17)).foregroundStyle(T.text.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
            BigButton(title: "Done. Sleep the laptop") { engine.done() }
            BigButton(title: "I need more time", prominent: false) { confirming = true }
            if engine.state.chain >= 1 {
                let cd = engine.config.cooldown(forChain: engine.state.chain)
                Text(cd > 0
                     ? "Asking for more starts a \(Engine.fmt(Double(cd))) pause, then you get up to \(engine.maxMinutesNow) min."
                     : "Asking for more gives you up to \(engine.maxMinutesNow) min. The next time costs a pause.")
                    .font(.system(size: 13)).foregroundStyle(T.text.opacity(0.45))
            }
            GraceLink(engine: engine)
        }
    }

    // "Are you sure?" with what you said the last few times you extended.
    private var confirm: some View {
        let recent = engine.sittingExtensions()
        let n = engine.extensionsThisSitting
        return Card {
            VStack(alignment: .leading, spacing: 8) {
                Text("Sure you need more?").font(.system(size: 32, weight: .bold, design: T.titleDesign))
                Text(n > 0
                     ? "You've already extended \(n) time\(n == 1 ? "" : "s") this sitting."
                     : "This would be your first extension this sitting.")
                    .font(.system(size: 16)).foregroundStyle(T.text.opacity(0.65))
            }
            BigButton(title: "No, I'm done. Sleep the laptop") { engine.done() }
            BigButton(title: "Yes, I need more time", prominent: false) {
                confirming = false
                engine.requestMoreTime()
            }
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("EARLIER THIS SITTING")
                        .font(.system(size: 11, weight: .semibold)).tracking(0.8)
                        .foregroundStyle(T.text.opacity(0.4))
                    ForEach(recent) { r in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Circle().fill(T.accent.opacity(0.8)).frame(width: 6, height: 6)
                                .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
                            Text(r.task ?? "").font(.system(size: 14)).lineLimit(1).truncationMode(.tail)
                                .foregroundStyle(T.text.opacity(0.85))
                            Spacer(minLength: 12)
                            Text(Self.when(r.start)).font(.system(size: 12)).monospacedDigit()
                                .foregroundStyle(T.text.opacity(0.45))
                        }
                    }
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 12).fill(T.text.opacity(0.05)))
            }
        }
    }

    private static func when(_ d: Date?) -> String {
        guard let d else { return "" }
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f.string(from: d)
    }
}

// MARK: - Heads-up banner (non-blocking)

struct HeadsUpView: View {
    var text: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "hourglass").font(.system(size: 14, weight: .semibold))
            Text(text).font(.system(size: 13, weight: .medium)).lineLimit(2)
            Spacer(minLength: 4)
            // Grip: says "drag me". The whole banner drags; near a screen edge it sticks to it.
            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(T.text.opacity(0.45))
                .help("Drag to move")
        }
        .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(T.card.opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(T.accent.opacity(0.6)))
        .foregroundStyle(T.text)
    }
}
