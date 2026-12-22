TwinChat v0.4.0 — lighter on battery and memory.

### What's New
- **Background tabs use less CPU.** Inactive macOS tabs are detached from the
  window and throttled by WebKit. Pages are told when they are hidden so they
  stop unnecessary animation and polling, while sockets stay alive for
  notifications.
- **Optional memory saver.** A new **Hemat memori** switch in Settings unloads
  hidden services after 5 minutes (and while the window stays hidden or locked).
  Sessions are kept and the tab reloads when opened again. Notifications and
  badges for unloaded services pause until they are reopened.
- **Memory pressure response.** On macOS, hidden tabs are unloaded automatically
  when the system reports memory pressure.
- **Less idle overhead.** Privacy blur styles only update when changed and no
  longer animate filter transitions. Popup windows no longer leak memory, and
  the Settings window is released when closed.

### macOS
- Universal app (Apple Silicon + Intel), ad-hoc signed, macOS 14+, ~1.9 MB.
- Three live tabs, separate sessions, unread badges, notifications, zoom, themes,
  privacy blur, PIN/Touch ID lock, settings window.
- The app stays in the background when the window is closed; use `⌘Q` to quit.

### Windows (experimental)
- Go + WebView2, no Electron. x86-64 and ARM64 executables included.
- Needs the WebView2 Runtime installed. If SmartScreen warns, choose
  More info → Run anyway.
- Feature parity with macOS except Windows Hello and taskbar overlay icons.
- The updater uses a small PowerShell helper to replace the running executable.

### Assets
- `TwinChat-macOS-universal.dmg` — drag-install disk image
- `TwinChat-macOS-universal.zip` — contains `TwinChat.app`
- `TwinChat-Windows-x64.exe` — Intel/AMD
- `TwinChat-Windows-arm64.exe` — Snapdragon
- `TwinChat-Windows.zip` — both Windows executables plus a short guide
- `checksums.txt` — SHA-256 hashes

The Windows build could not be runtime-tested from macOS. Reports are welcome.
