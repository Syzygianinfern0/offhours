import AppKit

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
