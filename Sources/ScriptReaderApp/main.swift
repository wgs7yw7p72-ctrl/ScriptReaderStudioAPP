import AppKit

// Configure the delegate inside a brief MainActor scope that exits BEFORE app.run().
// Keeping MainActor.assumeIsolated on the stack across NSApplication.run() corrupts
// SwiftUI's nested MainActor.assumeIsolated hit-testing on macOS 27+.
let app = NSApplication.shared
let appDelegate: AppDelegate = MainActor.assumeIsolated {
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    return delegate
}
withExtendedLifetime(appDelegate) {
    app.run()
}
