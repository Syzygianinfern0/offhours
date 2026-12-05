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
    let delegate = AppDelegate(simulate: CommandLine.arguments.contains("--simulate"))
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
