import Cocoa
let app=NSApplication.shared
MainActor.assumeIsolated{let delegate=Desktop();app.delegate=delegate;withExtendedLifetime(delegate){app.run()}}
