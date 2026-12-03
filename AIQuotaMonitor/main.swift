import AppKit

// Single-instance guard: if another instance is already running, focus it and exit cleanly.
if let bundleID = Bundle.main.bundleIdentifier {
    let myPID = ProcessInfo.processInfo.processIdentifier
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        .filter { $0.processIdentifier != myPID }
    if let existing = others.first {
        DistributedNotificationCenter.default().post(
            name: Notification.Name("com.local.HelloTouchBar.activateExisting"),
            object: nil
        )
        if #available(macOS 14.0, *) {
            existing.activate()
        } else {
            existing.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        }
        exit(0)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
