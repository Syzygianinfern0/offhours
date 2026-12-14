import SwiftUI

/// What you see when you open the laptop during a handoff: is the agent done, and how much of your time is left.
struct HandoffView: View {
    @ObservedObject var engine: Engine

    var body: some View {
        ZStack {
            OverlayBackground()
            if let h = engine.state.handoff { card(h) }
        }
    }

    private func card(_ h: Handoff) -> some View {
        let status = engine.handoffStatus
        let leftText = "\(h.plannedMinutes - engine.handoffUsedMinutes) min"
        return Card {
            VStack(alignment: .leading, spacing: 6) {
                Text("Handed off at \(Self.clock(h.since))")
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(T.text.opacity(0.55))
                Text(title(status)).font(.system(size: 34, weight: .bold, design: T.titleDesign))
            }
            Text("“\(h.task)”").font(.system(size: 18, weight: .medium))
                .lineLimit(3).fixedSize(horizontal: false, vertical: true)

            if !engine.agentChats.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(engine.agentChats) { chatRow($0) }
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 12).fill(T.text.opacity(0.05)))
            } else {
                Text(emptyNote(status)).font(.system(size: 15)).foregroundStyle(T.text.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if status == .working {
                BigButton(title: "Close it again. It's still working") { engine.handoffSleepAgain() }
                BigButton(title: "Look now anyway · \(leftText) left", prominent: false) { engine.resumeHandoff() }
            } else {
                BigButton(title: "Pick up where I left off · \(leftText) left") { engine.resumeHandoff() }
            }

            HStack {
                Button("Done for tonight. Sleep the laptop") { engine.done() }
                    .buttonStyle(.plain).foregroundStyle(T.text.opacity(0.6))
                Spacer()
                Text("You've used \(engine.handoffUsedMinutes) of \(h.plannedMinutes) min. The agent's time doesn't count.")
                    .foregroundStyle(T.text.opacity(0.45))
            }
            .font(.system(size: 13))
        }
    }

    private func title(_ s: Engine.HandoffStatus) -> String {
        switch s {
        case .needsYou: return "An agent needs you."
        case .ready: return engine.agentChats.count > 1 ? "Your agents are done." : "Your agent is done."
        case .working: return "Still working."
        case .noAgents, .noHarbor: return "Welcome back."
        }
    }

    private func emptyNote(_ s: Engine.HandoffStatus) -> String {
        s == .noHarbor
            ? "Offhours can't read Harbor's chats right now, so it can't tell whether your agent is done."
            : "No agent chat has been working since you handed off."
    }

    private func chatRow(_ c: AgentChat) -> some View {
        let (icon, label, color): (String, String, Color) = {
            switch c.state {
            case .ready: return ("checkmark.circle.fill", "Ready for you", T.accent)
            case .needsYou: return ("exclamationmark.bubble.fill", "Needs your input", T.warn)
            case .working: return ("ellipsis.circle", "Still working", T.text.opacity(0.5))
            case .waiting: return ("hourglass", "Waiting on background work", T.text.opacity(0.5))
            case .stopped: return ("stop.circle", "Stopped", T.text.opacity(0.5))
            case .unknown: return ("questionmark.circle", "Can't check right now", T.text.opacity(0.5))
            }
        }()
        return HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(color).font(.system(size: 15, weight: .semibold))
            Text(c.name).font(.system(size: 15)).lineLimit(1).truncationMode(.tail)
            if c.host != "local" {
                Text(c.host).font(.system(size: 12)).foregroundStyle(T.text.opacity(0.4))
            }
            Spacer(minLength: 12)
            Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(color)
        }
    }

    private static func clock(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "h:mm a"; return f.string(from: d)
    }
}
