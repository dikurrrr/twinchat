TwinChat v0.3.1 — security and reliability fixes on top of v0.3.0.

### What's New
- **Windows lock fixes.** Settings can no longer be used while the app is locked.
  Changing the PIN, disabling the lock, logging out, reloading and installing an
  update are blocked until you unlock, and the Settings window is hidden when the
  lock engages.
- **Windows logout finishes.** If a profile file is still locked, cleanup is now
  retried on the next launch instead of being silently skipped.
- **macOS Dock reopen.** After closing the window with "keep running", reopening
  it after the idle timeout now asks for your PIN before showing the messages.
- **Less exposure.** The Windows settings page no longer receives the stored PIN
  hash and salt.
- **README.** Corrected the macOS app size.

### macOS
- Universal app (Apple Silicon + Intel), ad-hoc signed, macOS 14+, ~1.8 MB.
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
