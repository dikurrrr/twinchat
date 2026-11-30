import AppKit

// Pemeriksaan cepat hashing PIN: TWINCHAT_SELFTEST=1.
if env["TWINCHAT_SELFTEST"] != nil {
  exit(Pin.selfTest() ? 0 : 1)
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.regular)
application.run()
