import AppKit

/// Runs work on the main actor from callbacks that arrive on other threads.
func onMain(_ body: @escaping @MainActor () -> Void) {
    DispatchQueue.main.async { MainActor.assumeIsolated(body) }
}

@main
enum Main {
    @MainActor
    static func main() {
        let arguments = CommandLine.arguments
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        if let flag = arguments.firstIndex(of: "--render-icon"), arguments.count > flag + 1 {
            Snapshots.renderIcon(to: URL(fileURLWithPath: arguments[flag + 1]))
            return
        }
        if let flag = arguments.firstIndex(of: "--snapshot"), arguments.count > flag + 1 {
            app.appearance = (arguments.contains("--light") ? Mode.light : .dark).appearance
            Snapshots.renderStates(to: URL(fileURLWithPath: arguments[flag + 1]))
            return
        }

        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
