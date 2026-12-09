import AppKit
import SwiftUI

MainActor.assumeIsolated {
    let app = NSApplication.shared
    if let i = CommandLine.arguments.firstIndex(of: "--render-themes"), i + 1 < CommandLine.arguments.count {
        app.setActivationPolicy(.prohibited)
        Renderer.runThemes(to: CommandLine.arguments[i + 1])
        exit(0)
    }
    if let i = CommandLine.arguments.firstIndex(of: "--render"), i + 1 < CommandLine.arguments.count {
        app.setActivationPolicy(.prohibited)
        Renderer.run(to: CommandLine.arguments[i + 1])
        exit(0)
    }
    // Dev aid: `--preview-banner [seconds]` shows the real, draggable heads-up banner, touching no state.
    if let i = CommandLine.arguments.firstIndex(of: "--preview-banner") {
        let secs = i + 1 < CommandLine.arguments.count ? Double(CommandLine.arguments[i + 1]) ?? 60 : 60
        app.setActivationPolicy(.accessory)
        let size = NSSize(width: 380, height: 58)
        let p = DraggablePanel(contentRect: NSRect(origin: DraggablePanel.defaultOrigin(size: size), size: size),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        Theme.current = Theme.named(Store(simulate: false).loadConfig().theme)
        let end = Date().addingTimeInterval(secs)
        let host = NSHostingView(rootView: HeadsUpView(text: "Preview · drag me · closes in \(Int(secs))s"))
        p.contentView = host
        p.orderFrontRegardless()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated {
                let left = end.timeIntervalSinceNow
                if left <= 0 { exit(0) }
                host.rootView = HeadsUpView(text: "Preview · drag me · closes in \(Int(left.rounded()))s")
            }
        }
        withExtendedLifetime(p) { app.run() }
        exit(0)
    }
    // Diagnostic: what Offhours sees in Harbor's chats (read-only).
    if CommandLine.arguments.contains("--harbor-status") {
        guard let snap = Harbor.read() else { print("Can't read \(Harbor.sessionsURL.path)"); exit(1) }
        print("Harbor saved \(Int(-snap.savedAt.timeIntervalSinceNow))s ago")
        for c in snap.chats where c.state != .stopped { print("\(c.state)\t\(c.host)\t\(c.name)") }
        exit(0)
    }
    let delegate = AppDelegate(simulate: CommandLine.arguments.contains("--simulate"))
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
