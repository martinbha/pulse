import AppKit

@MainActor
public final class PulseAppDelegate: NSObject, NSApplicationDelegate {
    private var runtime: PulseRuntime?
    private var statusItemController: StatusItemController?

    public func applicationWillFinishLaunching(_ notification: Notification) {
        runtime = PulseRuntime()
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        guard let runtime else { return }
        LaunchAtLoginService.live().reconcileAtStartup()
        self.statusItemController = StatusItemController(runtime: runtime)
    }
}
