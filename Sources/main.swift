import AppKit

let application = NSApplication.shared
let delegate = Murmur()
application.setActivationPolicy(.accessory)
application.delegate = delegate
application.run()
